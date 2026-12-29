module RadiantDrafts
  # The pages on the site that use a layout, snippet, stylesheet or script,
  # directly or by way of another. It looks for its name in Radius tags, so it
  # can miss one that's put together some other way.
  class Affected
    Found = Struct.new(:id, :title, :parent_id)

    def initialize(design)
      @design = design
    end

    # The home page first, as it's the best to look at.
    def pages = @pages ||= found.sort_by { [_1.parent_id ? 1 : 0, _1.title.to_s.downcase] }

    # Nothing uses it, on the site or off.
    def none? = pages.empty? && users.size == 1 && !(@design.is_a?(::Layout) && @design.pages.exists?) && !parts.any? { |_, _, text| uses?(@design, text) }

    private

    # The design, and other designs that use it.
    def users
      @users ||= [@design].tap do |all|
        others = (::Layout.all.to_a + (defined?(::Snippet) ? ::Snippet.all.to_a : [])).map { [_1, _1.content.to_s] }
        sheets = parts.select { |_, sheet, _| sheet }.map { |id, _, text| [::Page.find(id), text] }
        others.concat(sheets).then do |rest|
          loop do
            more, rest = rest.partition { |other, text| all.exclude?(other) && all.any? { uses?(_1, text) } }
            all.concat(more.map(&:first).uniq)
            break if more.empty?
          end
        end
      end
    end

    def found
      layouts = users.grep(::Layout).map(&:id)
      using = parts.reject { |_, sheet, _| sheet }.select { |_, _, text| users.any? { uses?(_1, text) } }.map(&:first).to_set
      live = rows.values.select { |row| Guard.on_site?(row[:status_id]) && !sheet?(row[:class_name]) }
      live.select { using.include?(_1[:id]) || layouts.include?(layout_of(_1)) }.map { Found.new(_1[:id], _1[:title], _1[:parent_id]) }
    end

    COLUMNS = %i[id title parent_id layout_id status_id class_name].freeze

    def rows = @rows ||= ::Page.unscoped.pluck(*COLUMNS).to_h { [_1.first, COLUMNS.zip(_1).to_h] }

    # A page without a layout has the one above it.
    def layout_of(row)
      seen = Set.new
      row = rows[row[:parent_id]] while row && row[:layout_id].nil? && seen.add?(row[:id])
      row && row[:layout_id]
    end

    def parts
      @parts ||= ::PagePart.unscoped.where("content LIKE ? OR content LIKE ? OR content LIKE ?", "%<r:%", "%/css/%", "%/js/%")
                           .pluck(:page_id, :content).filter_map { |id, text| [id, sheet?(rows[id][:class_name]), text] if rows[id] }
    end

    def sheet?(class_name) = class_name.in?(%w[StylesheetPage JavascriptPage])

    def uses?(design, text) = text.match?(pattern(design))

    def pattern(design)
      (@patterns ||= {})[design] ||= begin
        name = Regexp.escape(design.is_a?(::Page) ? design.slug : design.name)
        case design
        when ::Layout then /<r:inside_layout\b[^>]*\bname\s*=\s*(["'])\s*#{name}\s*\1/
        when ::Page then %r{<r:(?:stylesheet|javascript)\b[^>]*\b(?:slug|name)\s*=\s*(["'])#{name}\1|#{Regexp.escape(design.path.sub(/\?.*/, ''))}(?![\w.-])}
        else /<r:snippet\b[^>]*\bname\s*=\s*(["'])\s*#{name}\s*\1/
        end
      end
    end
  end
end
