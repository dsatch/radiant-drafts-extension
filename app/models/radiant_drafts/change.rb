module RadiantDrafts
  # A change somebody has made to a page, layout, snippet, stylesheet or
  # script, kept apart from it until it's approved. Or a new one of those. A
  # person saves a new page as a draft instead, but an assistant suggests one.
  #
  #   later -> waiting -> approved -> undone
  #               |    -> scheduled -> approved, or back to waiting
  #               |    -> declined
  #               |    -> withdrawn, by the assistant that suggested it
  class Change < ActiveRecord::Base
    self.table_name = "radiant_drafts_changes"

    # Why a change can't be decided on just now, in words for the person.
    class Refused < StandardError; end

    OPEN = %w[later waiting].freeze
    DECIDED = %w[approved declined undone withdrawn].freeze
    STATES = (OPEN + %w[scheduled] + DECIDED).freeze
    SETTLED = "COALESCE(radiant_drafts_changes.undone_at, radiant_drafts_changes.decided_at)".freeze # when it was last decided on
    KINDS = { "page" => "Page", "layout" => "Layout", "snippet" => "Snippet", "stylesheet" => "StylesheetPage", "javascript" => "JavascriptPage" }.freeze

    belongs_to :author, class_name: "::User", optional: true
    belongs_to :set, class_name: "RadiantDrafts::ChangeSet", optional: true, inverse_of: :changes_in

    %i[base wanted before after approval].each { serialize _1, coder: JSON }

    validates :state, inclusion: { in: STATES }
    validates :kind, inclusion: { in: KINDS.keys }
    validates :note, :decision, length: { maximum: 2000 }

    scope :undecided, -> { where(state: OPEN + %w[scheduled]) }
    scope :waiting, -> { where(state: "waiting") }
    scope :scheduled, -> { where(state: "scheduled") }
    scope :decided, -> { where(state: DECIDED) }
    scope :latest, -> { order(Arel.sql("#{SETTLED} DESC"), id: :desc) }
    scope :due, -> { scheduled.where(go_live_at: ..Time.current) }

    # People see their own. Somebody who can approve also sees those that were
    # sent, for what they can edit.
    scope :visible_to, ->(user) {
      own = where(author_id: user.id)
      next own unless RadiantDrafts.approver?(user)

      sent = where.not(state: "later")
      sent = sent.where(kind: "page") unless RadiantDrafts.designer?(user)
      sent = sent.where(subject_id: decidable_pages(sent, user)).or(sent.where(id: decidable_new_pages(sent, user))) if RadiantDrafts.limited?(user)
      own.or(sent)
    }

    def self.decidable_pages(changes, user)
      ::Page.where(id: changes.distinct.pluck(:subject_id)).select { RadiantDrafts.can_edit?(user, _1) }.map(&:id)
    end

    def self.decidable_new_pages(changes, user)
      changes.undecided.where(subject_id: nil).select { RadiantDrafts.can_edit?(user, _1.new_subject) }.map(&:id)
    end

    def self.kind_of(record) = KINDS.key(record.class.name) || ("page" if record.is_a?(::Page))
    def self.about(record) = where(kind: kind_of(record), subject_id: record.id)

    # Finds what a list of changes is about, a kind at a time.
    def self.with_subjects(changes)
      changes.to_a.group_by(&:kind).each_value do |alike|
        records = alike.first.subject_class&.where(id: alike.filter_map(&:subject_id))&.index_by(&:id) || {}
        alike.each { _1.subject = records[_1.subject_id] }
      end
      changes
    end

    STATES.each { |name| define_method(:"#{name}?") { state == name } }

    def open? = OPEN.include?(state)
    def by?(user) = author_id.present? && author_id == user&.id
    def editable_by?(user) = open? && (by?(user) || (waiting? && RadiantDrafts.can_decide?(user, self)))

    # None when its extension has been taken off the site.
    def subject_class = KINDS.fetch(kind).safe_constantize

    # What the change is to. None when it's something new.
    def subject
      return @subject if defined?(@subject)

      @subject = subject_id && subject_class&.find_by(id: subject_id)
    end

    def subject=(record)
      self.kind = self.class.kind_of(record) || kind if record
      self.subject_id = record.id if record
      @subject = record
    end

    def reload(...) = super.tap { forget_subject }
    def lock!(...) = super.tap { forget_subject }

    def subject_or_new = subject || new_subject

    def new_subject
      kind = subject_class or return
      return kind.new(parent_id: wanted["parent_id"]) unless design?

      kind.respond_to?(:new_with_defaults) ? kind.new_with_defaults : kind.new
    end

    def design? = kind != "page"
    def new_one? = subject_id.nil?
    def by_assistant? = assistant_id.present?
    def written_by?(user) = by?(user) && !by_assistant?
    def title = (subject && self.class.name_for(subject)) || self[:title].to_s

    def self.name_for(record) = record.is_a?(::Page) ? record.title.to_s : record.name.to_s

    # On its own, so that it can be treated as a set of one.
    def changes_in = [self]

    # Itself and the rest of its set.
    def changes_with = set ? set.changes_in : changes_in

    def merge(choices = {}) = Merge.new(base: base, live: Snapshot.of(subject), wanted: wanted, choices: choices)

    # Undoing is a change as well: from the page as approving left it, back to
    # the page before.
    def undo_merge(choices = {}) = Merge.new(base: after, live: Snapshot.of(subject), wanted: before, choices: choices)

    # What to show: the change beside the live page if it's still to be decided,
    # or else what it did, whatever has happened to the page since.
    def comparison(_ = nil)
      if open? || scheduled? then merge(approval ? approval["choices"] : {})
      elsif approved? || undone? then Merge.new(base: before, live: before, wanted: after)
      else Merge.new(base: base, live: base, wanted: wanted)
      end
    end

    # Something new that was approved, so undoing it takes it away again.
    def made_new? = before == {}

    def send_for_approval
      with_lock { later? && update!(state: "waiting", sent_at: Time.current) }
    end

    def take_back
      with_lock { waiting? ? update!(state: "later", sent_at: nil) : refuse(:already_decided) }
    end

    # By the assistant that suggested it. Not once a person has worked on it,
    # or is deciding on it with others.
    def withdraw
      with_lock do
        refuse(:already_decided) unless waiting?
        refuse(:not_yours_now) if edited_by_name || set_id
        update!(state: "withdrawn", decided_by_name: author_name.truncate(100), decided_at: Time.current, held: nil)
      end
      Decision.new([self]).forget_oldest
    end

    # Puts the change on the site, or sees that it goes there at a time. False
    # when the live page was chosen for everything, so there was nothing to do.
    def approve(user, seen:, choices: {}, go_live_at: nil)
      Decision.new([self]).approve(user, seen: seen, choices: { id.to_s => choices }, go_live_at: go_live_at)
      !declined?
    end

    def decline(user, reason) = Decision.new([self]).decline(user, reason)
    def undo(user, seen:, choices: {}) = Decision.new([self]).undo(user, seen: seen, choices: { id.to_s => choices })

    # Saves it on the site as a comparison has it.
    #
    # updated_at is set so that somebody with the page's form open is told
    # that the page has changed, even if only a part has.
    def save_to_site(merge, undone_by: nil)
      record = subject_or_new
      refuse(:nothing_above) if !design? && new_one? && !::Page.exists?(id: merge.result["parent_id"])
      Snapshot.apply(record, merge.live, merge.result)
      record.updated_at = Time.current
      History.as(**source(undone_by)) { record.save! }
      record.reload
      self.subject = record
    end

    def refuse(reason) = raise(Refused, I18n.t("radiant_drafts.refused.#{reason}"))

    private

    # For the page's history.
    def source(undone_by)
      return { how: "undone", user_id: undone_by.id, user_name: undone_by.name, change_id: id } if undone_by

      { how: "approved", user_id: author_id, user_name: author_name, approved_by_name: decided_by_name, change_id: id }
    end

    def forget_subject = (remove_instance_variable(:@subject) if defined?(@subject))
  end
end
