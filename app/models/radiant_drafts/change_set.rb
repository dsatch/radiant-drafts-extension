module RadiantDrafts
  # Changes by one person that are sent and decided together, so that all of
  # them go on the site or none do.
  class ChangeSet < ActiveRecord::Base
    self.table_name = "radiant_drafts_sets"

    belongs_to :author, class_name: "::User", optional: true
    has_many :changes_in, -> { order(:id) }, class_name: "RadiantDrafts::Change", foreign_key: :set_id, inverse_of: :set, dependent: :nullify

    validates :name, presence: true, length: { maximum: 100 }
    validates :note, length: { maximum: 2000 }

    # Their own, and those they could decide on.
    def self.visible_to(user, id)
      set = find(id)
      raise ActiveRecord::RecordNotFound unless set.visible_to?(user)

      set
    end

    # Puts some of somebody's unsent changes in a set. One to each page, as
    # they're all put on the site at the same moment.
    def self.gather(user, ids, name: nil, into: nil)
      transaction do
        changes = Change.lock.where(id: ids, author_id: user.id, state: "later", set_id: nil).order(:id).to_a
        raise Change::Refused, I18n.t("radiant_drafts.refused.none_ticked") if changes.empty?

        set = into || create!(name: name, author: user, author_name: user.name)
        changes.each { _1.update!(set: set) }
        set.reload.refuse(:same_twice) unless set.one_each?
        set
      end
    end

    def by?(user) = author_id.present? && author_id == user&.id
    def visible_to?(user) = by?(user) || (state != "later" && RadiantDrafts.can_decide?(user, self))
    def one_each? = changes_in.reject(&:new_one?).then { |all| all.uniq { [_1.subject_class.base_class, _1.subject_id] }.size == all.size }

    # They're all the same until they're decided. After that one can be undone
    # without the rest.
    def state = %w[later waiting scheduled approved].find { |state| changes_in.any? { _1.state == state } } || changes_in.first&.state.to_s

    Change::STATES.each { |name| define_method(:"#{name}?") { state == name } }
    def open? = Change::OPEN.include?(state)

    def title = name
    def lead = changes_in.find { _1.state == state }
    def undone_at = (changes_in.filter_map(&:undone_at).max if undone?)
    delegate :sent_at, :go_live_at, :held, :decided_at, :decided_by_name, :decision, to: :lead, allow_nil: true

    def send_for_approval
      with_lock do
        next false unless later?

        changes_in.each { _1.update!(state: "waiting", sent_at: Time.current) }
        true
      end
    end

    def take_back
      with_lock do
        refuse(:already_decided) unless waiting?
        changes_in.each { _1.update!(state: "later", sent_at: nil) }
      end
    end

    def refuse(reason) = raise(Change::Refused, I18n.t("radiant_drafts.refused.#{reason}"))
  end
end
