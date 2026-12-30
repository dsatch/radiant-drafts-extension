module RadiantDrafts
  # Draws a page as a change would have it, as Radiant's own preview does, and
  # saves nothing. A change to a layout, snippet or stylesheet is shown on one
  # of the pages that use it, and one in a set with the rest of the set.
  #
  # A version of a page from its history is drawn the same way.
  class Preview
    class NothingToShow < StandardError; end

    def initialize(change, request, response)
      @change, @request, @response = change, request, response
    end

    # On is the page to show a design on.
    def draw(on = nil)
      on = @change.design? ? design_page(on) : nil
      ::Page.transaction do
        Current.set(asker: nil) do # nothing here is kept
          before = on ? others + [@change] : others
          # A stylesheet's text has to go in the page itself.
          sheets = before.map { [_1, put(_1)] }.filter_map { |change, record| ::Page.find(record.id) if change.kind == "stylesheet" }
          process(on ? ::Page.find(on) : changed_page)
          put_styles_in(sheets)
        end
        raise ActiveRecord::Rollback
      end
    end

    private

    def others = @change.set && !decided? ? @change.set.changes_in.reject { _1 == @change } : []
    def decided? = Change::DECIDED.include?(@change.state)

    def design_page(on)
      raise NothingToShow if @change.new_one? || @change.kind == "javascript" || @change.subject.nil?

      pages = Affected.new(@change.subject).pages.map(&:id)
      pages.find { _1.to_s == on.to_s } || pages.first || raise(NothingToShow)
    end

    def put(change)
      record, merge = change.subject_or_new, change.comparison
      Snapshot.apply(record, Snapshot.of(change.subject), merge.result)
      record.save!(validate: false)
      record
    end

    def changed_page
      return new_page if @change.new_one?

      page, result = ::Page.find(@change.subject_id), @change.comparison.result
      live = Snapshot.of(page)
      attach(page, result[Snapshot::FILES]) if live[Snapshot::FILES] != result[Snapshot::FILES]
      page = page.becomes(::Page.descendant_class(result["class_name"])) if result["class_name"] != live["class_name"]
      Snapshot.apply(page, live, result)
    end

    def new_page
      raise NothingToShow if @change.undone? || @change.wanted["parent_id"].nil?

      ::Page.find(put(@change).id)
    end

    # Tags find a page's files in the database, so they're put there while
    # the page is drawn.
    def attach(page, ids)
      page.page_attachments.klass.where(page_id: page.id).delete_all
      ids = Array(ids) & page.page_attachments.klass.reflect_on_association(:asset).klass.where(id: ids).ids # some may be gone since
      rows = ids.each_with_index.map { |id, i| { page_id: page.id, asset_id: id, position: i + 1 } }
      page.page_attachments.klass.insert_all(rows) if rows.any?
      page.page_attachments.reset
    end

    def process(page)
      page.published_at ||= Time.current
      page.pagination_parameters = { page: 1, per_page: 50 }
      page.process(@request, @response)
    end

    # The browser would ask for a linked stylesheet by itself, and be given the
    # one that's on the site.
    def put_styles_in(sheets)
      return if sheets.empty?

      @response.body = sheets.inject(@response.body.to_s) do |html, sheet|
        address = sheet.path.sub(/\?.*/, "")
        html.gsub(%r{<link\b[^>]*\bhref\s*=\s*(["'])(?:https?://[^/"']+)?#{Regexp.escape(address)}(?:\?[^"']*)?\1[^>]*>}i) { "<style>#{styles(sheet, File.dirname(address))}</style>" }
      end
    end

    # Addresses in a stylesheet start from where it is.
    def styles(sheet, folder)
      sheet.render.to_s.gsub(%r{url\(\s*(["']?)(?![a-z][a-z0-9+.-]*:|/|#|["'])}i) { "url(#{$1}#{folder}/" }.gsub("</", "<\\/")
    end
  end
end
