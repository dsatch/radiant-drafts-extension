module RadiantDrafts
  # A page that has been deleted, with all that's needed to make it again.
  # Radiant deletes the pages below one with it, so each of those has one of
  # these too, which says which page it went with.
  #
  # They're kept for as long as every version of a page is (History), and so are
  # the page's versions.
  class DeletedPage < ActiveRecord::Base
    self.table_name = "radiant_drafts_deleted_pages"

    # What's in a page's own row that's kept another way, or worked out when
    # it's saved. The rest includes what other extensions added.
    NOT_KEPT = (Snapshot::DETAILS + %w[id parent_id lock_version updated_at virtual allowed_children_cache]).freeze

    serialize :contents, coder: SavedVersion::Packed

    has_many :below, class_name: "RadiantDrafts::DeletedPage", foreign_key: :top_id
    belongs_to :top, class_name: "RadiantDrafts::DeletedPage", optional: true

    scope :tops, -> { where(top_id: nil) }
    scope :listed, -> { order(created_at: :desc, id: :desc).select(column_names - %w[contents]) } # the contents can be long

    # Before a page is deleted, and the pages below it.
    def self.keep(page)
      return if page.new_record? || Snapshot.sheet?(page) || !History.on? || History.months.zero?

      above = find_by(page_id: page.parent_id) if page.parent_id
      source = Current.source || History.whoever
      History.catch_up("Page", page.id) # so that its history has it as it was, when it comes back
      create!(page_id: page.id, parent_id: page.parent_id, top_id: above && (above.top_id || above.id), title: page.title, path: page.path,
              user_id: source.user_id, user_name: source.user_name,
              contents: { "page" => own(page), "items" => Snapshot.of(page), "groups" => groups_of(page) })
    end

    # Times to the microsecond, which as JSON they wouldn't be.
    def self.own(page) = page.attributes.except(*NOT_KEPT).transform_values { _1.acts_like?(:time) ? _1.utc.iso8601(6) : _1 }

    def self.groups?(page) = !!page.class.reflect_on_association(:permissions)
    def self.groups_of(page) = groups?(page) ? page.groups.map { { "id" => _1.id, "name" => _1.name } } : []

    def self.forget_old
      tops.where(created_at: ...History.months.months.ago).select(:id).each(&:delete_for_good)
    end

    # With the pages below it, and all their versions.
    def delete_for_good
      transaction do
        family = self.class.where(id: id).or(self.class.where(top_id: id))
        SavedVersion.where(kind: "page", subject_id: family.pluck(:page_id)).delete_all
        family.delete_all
      end
    end

    # Makes the page again, and those below it. Any that were on the site are
    # drafts now.
    def bring_back(user) = BringingBack.new(self, user).tap(&:call)
  end
end
