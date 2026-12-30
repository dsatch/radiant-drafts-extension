module RadiantDrafts
  # Makes a deleted page again, with those that were below it, as they were
  # except that none is on the site: since then its groups may have gone, and
  # a page for members only mustn't appear for everybody.
  #
  # A page has the number it had, so that whatever knew it by that finds it.
  class BringingBack
    attr_reader :page, :pages, :lost_groups

    def initialize(deleted, user)
      @deleted, @user = deleted, user
      @pages, @lost_groups = [], []
    end

    def call
      DeletedPage.transaction do
        @deleted.lock!
        refuse(:went_with, title: @deleted.top.title) if @deleted.top
        parent = place
        below = @deleted.below.to_a.group_by(&:parent_id)
        History.as(how: "restored", user_id: @user.id, user_name: @user.name) { @page = make(@deleted, parent, below) }
      end
    end

    # Whether it's somewhere else now, or has another address, as its own was
    # taken.
    def moved? = @moved
    def renamed? = @renamed

    private

    # Under the page it was under. If that has gone for good, under the home
    # page.
    def place
      home = ::Page.find_by(parent_id: nil)
      return if @deleted.parent_id.nil? && home.nil?

      parent = @deleted.parent_id && ::Page.find_by(id: @deleted.parent_id)
      return parent if parent

      above = @deleted.parent_id && DeletedPage.find_by(page_id: @deleted.parent_id)
      refuse(:parent_deleted, title: above.title) if above
      refuse(:no_home) unless home
      @moved = true
      home
    end

    def make(deleted, parent, below)
      kept, items = deleted.contents.values_at("page", "items")
      page = type(items["class_name"]).new(kept.slice(*::Page.column_names).except("position"))
      page.id = deleted.page_id unless ::Page.exists?(id: deleted.page_id)
      page.parent_id = parent&.id
      Snapshot.apply(page, {}, items.except("class_name", ("layout_id" unless ::Layout.exists?(id: items["layout_id"]))))
      page.status_id = Status[:draft].id if Guard.on_site?(page.status_id)
      page.slug = free_slug(page, parent)
      limit(page, deleted.contents["groups"])
      page.save!
      put_in_order(page, kept["position"])
      deleted.delete
      @pages << page
      below.fetch(deleted.page_id, []).sort_by { _1.contents["page"]["position"].to_i }.each { make(_1, page, below) }
      page
    end

    # An ordinary page, if its type's extension has been taken off the site.
    def type(name) = name != "Page" && ::Page.is_descendant_class_name?(name) ? name.constantize : ::Page

    def free_slug(page, parent)
      return page.slug if parent.nil?

      slug = page.slug == "/" ? page.title.parameterize.presence || "home" : page.slug
      taken = ::Page.where(parent_id: parent.id).pluck(:slug).to_set
      free = [slug, *(2..taken.size + 2).map { "#{slug.first(90)}-#{_1}" }].find { taken.exclude?(_1) }
      @renamed = true if free != page.slug
      free
    end

    # To the groups it was for that are still there.
    def limit(page, groups)
      return if groups.blank?

      found = DeletedPage.groups?(page) ? page.class.reflect_on_association(:groups).klass.where(id: groups.pluck("id")).to_a : []
      page.groups = found if found.any?
      @lost_groups |= groups.reject { |group| found.any? { _1.id == group["id"] } }.pluck("name")
    end

    # Where it was among the pages beside it, or last if there are fewer now.
    def put_in_order(page, position)
      return if position.nil? || @moved && page.id == @deleted.page_id

      last = ::Page.where(parent_id: page.parent_id).maximum(:position)
      page.update!(position: position) if position.between?(1, last - 1)
    end

    def refuse(reason, **words) = raise(Change::Refused, I18n.t("radiant_drafts.deleted.refused.#{reason}", **words))
  end
end
