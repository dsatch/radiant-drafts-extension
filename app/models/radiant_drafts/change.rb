module RadiantDrafts
  # A change somebody has made to a page, kept apart from the page until it's
  # approved.
  #
  #   later -> waiting -> approved -> undone
  #                    -> declined
  class Change < ActiveRecord::Base
    self.table_name = "radiant_drafts_changes"

    # Why a change can't be decided on just now, in words for the person.
    class Refused < StandardError; end

    OPEN = %w[later waiting].freeze
    DECIDED = %w[approved declined undone].freeze

    belongs_to :page, class_name: "::Page", inverse_of: :suggested_changes
    belongs_to :author, class_name: "::User", optional: true

    %i[base wanted before after].each { serialize _1, coder: JSON }

    validates :state, inclusion: { in: OPEN + DECIDED }
    validates :note, :decision, length: { maximum: 2000 }

    scope :undecided, -> { where(state: OPEN) }
    scope :waiting, -> { where(state: "waiting") }
    scope :decided, -> { where(state: DECIDED) }

    # People see their own. Somebody who can approve also sees those that were
    # sent, for the pages they can edit.
    scope :visible_to, ->(user) {
      own = where(author_id: user.id)
      next own unless RadiantDrafts.approver?(user)

      sent = where.not(state: "later")
      sent = sent.where(page_id: decidable_pages(sent, user)) if RadiantDrafts.limited?(user)
      own.or(sent)
    }

    def self.decidable_pages(changes, user)
      ::Page.where(id: changes.distinct.pluck(:page_id)).select { RadiantDrafts.can_edit?(user, _1) }.map(&:id)
    end

    OPEN.each { |name| define_method(:"#{name}?") { state == name } }
    DECIDED.each { |name| define_method(:"#{name}?") { state == name } }

    def open? = OPEN.include?(state)
    def by?(user) = author_id.present? && author_id == user&.id
    def editable_by?(user) = open? && (by?(user) || (waiting? && RadiantDrafts.can_decide?(user, page)))

    def merge(choices = {}) = Merge.new(base: base, live: Snapshot.of(page), wanted: wanted, choices: choices)

    # Undoing is a change as well: from the page as approving left it, back to
    # the page before.
    def undo_merge(choices = {}) = Merge.new(base: after, live: Snapshot.of(page), wanted: before, choices: choices)

    def send_for_approval
      with_lock { update!(state: "waiting", sent_at: Time.current) if later? }
    end

    def take_back
      with_lock { waiting? ? update!(state: "later", sent_at: nil) : refuse(:already_decided) }
    end

    # Puts the change on the site. False when the live page was chosen for
    # everything, so there was nothing to put there.
    def approve(user, seen:, choices: {})
      decide(user, seen, choices, :merge) do |merge|
        decided = { decided_by_name: user.name, decided_at: Time.current }
        if merge.taken.empty?
          update!(state: "declined", decision: I18n.t("radiant_drafts.kept_live"), **decided)
        else
          self.before = merge.live
          save_page(merge)
          update!(state: "approved", after: Snapshot.of(page), **decided)
        end
        forget_oldest
      end
      approved?
    end

    def decline(user, reason)
      with_lock do
        refuse(:already_decided) unless waiting?
        update!(state: "declined", decided_by_name: user.name, decided_at: Time.current, decision: reason.presence)
      end
    end

    def undo(user, seen:, choices: {})
      decide(user, seen, choices, :undo_merge) do |merge|
        refuse(:nothing_to_undo) if merge.taken.empty?
        save_page(merge)
        update!(state: "undone", undone_by_name: user.name, undone_at: Time.current)
      end
    end

    private

    # Everything a decision needs to be sure of, with the page and the change
    # held still while it's made.
    def decide(user, seen, choices, kind)
      transaction do
        ::Page.lock.find(page_id)
        lock!
        refuse(:already_decided) unless kind == :merge ? waiting? : approved?
        merge = public_send(kind, choices)
        refuse(:changed_since) unless ActiveSupport::SecurityUtils.secure_compare(merge.fingerprint, seen.to_s)
        refuse(:choose) if merge.unresolved.any?
        refuse(:too_much) unless Reach.new(user, merge).allowed?
        yield merge
      end
    end

    # updated_at is set so that somebody with the page's form open is told
    # that the page has changed, even if only a part has.
    def save_page(merge)
      Snapshot.apply(page, merge.live, merge.result)
      page.updated_at = Time.current
      page.save!
      page.reload
    end

    def forget_oldest
      extra = self.class.where(page_id: page_id).decided.order(decided_at: :desc, id: :desc).offset(RadiantDrafts.keep).pluck(:id)
      self.class.where(id: extra).delete_all
    end

    def refuse(reason) = raise(Refused, I18n.t("radiant_drafts.refused.#{reason}"))
  end
end
