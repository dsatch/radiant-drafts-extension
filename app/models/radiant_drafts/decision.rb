module RadiantDrafts
  # Approving, turning down or undoing one change, or all of a set's. Either
  # everything it does is saved or nothing is.
  class Decision
    # What pages use goes on the site before they do, and comes off after.
    ORDER = %w[layout snippet stylesheet javascript page].freeze

    class << self
      # The same for the same changes to the same live pages, so that nobody
      # approves something other than what they were shown.
      def fingerprint(merges)
        return merges.values.first.fingerprint if merges.one?

        Digest::SHA256.hexdigest(merges.map { |change, merge| [change.id, merge.fingerprint] }.sort.to_json)
      end

      # Puts approved changes on the site when their time has come. Called as
      # the site is visited, so it's quick when there's nothing to do, and
      # never stops a visit. Gives those that had to be held back.
      def put_due_live
        return [] unless Change.due.exists?

        Change.due.order(:id).to_a.group_by { _1.set_id || "change #{_1.id}" }.values.filter_map { new(_1).go_live }
      rescue StandardError => error
        Rails.logger.error("Putting changes live: #{error.class}: #{error.message}")
        []
      end
    end

    def initialize(changes)
      @changes = changes.sort_by { [ORDER.index(_1.kind), _1.id] }
    end

    def merges(choices = {}, kind = :merge) = @changes.index_with { |change| change.public_send(kind, choices[change.id.to_s] || {}) }

    def approve(user, seen:, choices: {}, go_live_at: nil)
      deciding(user, "waiting", :merge, seen, choices) do |merges|
        by = { decided_by_name: user.name, decided_by_id: user.id, decided_at: Time.current, held: nil }
        if go_live_at&.future? && merges.values.any? { _1.taken.any? }
          merges.each { |change, merge| change.update!(state: "scheduled", go_live_at: go_live_at, approval: { "seen" => merge.fingerprint, "choices" => merge.choices }, **by) }
        else
          merges.each_key { _1.assign_attributes(go_live_at: nil, **by) }
          put_live(merges)
        end
      end
    end

    def decline(user, reason)
      Change.transaction do
        hold_still("waiting")
        @changes.each { _1.update!(state: "declined", decided_by_name: user.name, decided_by_id: user.id, decided_at: Time.current, decision: reason.presence, held: nil) }
        forget_oldest
      end
    end

    # Back to waiting, for somebody to decide again.
    def unschedule(why = nil)
      Change.transaction do
        hold_still("scheduled")
        @changes.each { _1.update!(state: "waiting", held: why, approval: nil, decided_by_name: nil, decided_by_id: nil, decided_at: nil) }
      end
    end

    def undo(user, seen:, choices: {})
      deciding(user, "approved", :undo_merge, seen, choices) do |merges|
        merges.to_a.reverse_each do |change, merge|
          change.refuse(:nothing_to_undo) if merge.taken.empty? && merges.one?
          change.made_new? ? take_away(change, merge, user) : change.save_to_site(merge, undone_by: user)
          change.update!(state: "undone", undone_by_name: user.name, undone_at: Time.current)
        end
        forget_oldest
      end
    end

    # The changes, if they had to be held back.
    def go_live
      held = nil
      as_approver do
        Change.transaction do
          @changes.each(&:lock!)
          next unless @changes.all? { _1.scheduled? && _1.go_live_at <= Time.current } # somebody else's visit did it

          hold_subjects
          # Such as somebody whose login was taken away, perhaps for good reason.
          approver = ::User.find_by(id: @changes.first.decided_by_id)
          next held = I18n.t("radiant_drafts.held.approver") unless @changes.all? { RadiantDrafts.can_decide?(approver, _1) }

          merges = @changes.index_with { _1.merge(_1.approval["choices"]) }
          next held = I18n.t("radiant_drafts.held.changed") unless merges.all? { |change, merge| merge.fingerprint == change.approval["seen"] }

          put_live(merges)
        end
      end
      hold_back(held) if held
    rescue ActiveRecord::RecordInvalid => invalid
      hold_back(I18n.t("radiant_drafts.held.invalid", why: invalid.record.errors.full_messages.to_sentence))
    rescue ActiveRecord::LockWaitTimeout, ActiveRecord::Deadlocked, ActiveRecord::StatementTimeout, ActiveRecord::ConnectionNotEstablished
      raise # the next visit tries again
    rescue StandardError => error
      Rails.logger.error("Putting change #{@changes.map(&:id).join(', ')} live: #{error.class}: #{error.message}")
      hold_back(I18n.t("radiant_drafts.held.failed"))
    end

    # Keeps so many decided changes to each thing, and so many of each kind
    # that came to nothing, and so are to nothing. Never forgets the ones that
    # are being decided, which are about to be shown.
    #
    # Withdrawn ones are counted apart, or an assistant could suggest and
    # withdraw until there was nothing left that a person could undo.
    def forget_oldest
      extra = @changes.map { [_1.kind, _1.subject_id] }.uniq.flat_map do |kind, subject_id|
        decided = Change.decided.where(kind: kind, subject_id: subject_id).latest
        [decided.where.not(state: "withdrawn"), decided.where(state: "withdrawn")].flat_map { _1.pluck(:id).drop(RadiantDrafts.keep) }
      end - @changes.map(&:id)
      return if extra.empty?

      Change.where(id: extra).delete_all
      ChangeSet.where.missing(:changes_in).delete_all
    end

    private

    def hold_back(why)
      @changes.each(&:reload)
      unschedule(why)
      @changes
    rescue Change::Refused
      nil # somebody has decided in the meantime
    end

    # Everything a decision needs to be sure of, with the pages and the
    # changes held still while it's made.
    def deciding(user, state, kind, seen, choices)
      Change.transaction do
        hold_still(state)
        merges = merges(choices, kind)
        refuse(:changed_since) unless ActiveSupport::SecurityUtils.secure_compare(self.class.fingerprint(merges), seen.to_s)
        refuse(:choose) if merges.values.any? { _1.unresolved.any? }
        refuse(:too_much) unless merges.values.all? { Reach.new(user, _1).allowed? }
        yield merges
      end
    end

    def hold_still(state)
      @changes.each(&:lock!)
      refuse(:already_decided) unless @changes.any? && @changes.all? { _1.state == state }
      hold_subjects
    end

    def hold_subjects = @changes.each { |change| change.subject&.lock! }

    def put_live(merges)
      merges.each do |change, merge|
        if merge.taken.empty?
          change.update!(state: "declined", decision: I18n.t("radiant_drafts.kept_live"))
        else
          change.before = merge.live
          record = change.save_to_site(merge)
          change.update!(state: "approved", after: Snapshot.of(record), approval: nil,
                         base: {}, wanted: {}) # what it did says all that's needed now, in half the room
        end
      end
      forget_oldest
    end

    # The change is let go of first, as what belongs to a layout goes with it.
    def take_away(change, merge, user)
      record = change.subject
      change.refuse(:used_since) unless record && merge.live == change.after && unused?(change, record)
      change.update!(subject_id: nil, title: change.title)
      History.as(how: "undone", user_id: user.id, user_name: user.name) { record.destroy! }
    end

    # Deleting a page would take those below it as well.
    def unused?(change, record) = change.design? ? Affected.new(record).none? : record.children.none?

    # Snippets, and other records that include Radiant's UserActionStamps, keep
    # who last saved them. The visitor whose visit put a change live had
    # nothing to do with it.
    def as_approver
      was = UserActionObserver.current_user
      UserActionObserver.current_user = ::User.find_by(id: @changes.first.decided_by_id)
      Current.set(asker: nil) { yield }
    ensure
      UserActionObserver.current_user = was
    end

    def refuse(reason) = @changes.first.refuse(reason)
  end
end
