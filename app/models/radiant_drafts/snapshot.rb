module RadiantDrafts
  # A page, layout, snippet, stylesheet or script as a list of items that can
  # be compared: its details, and each part and field. What isn't here can't be
  # in a change, and that's on purpose for who may see or edit a page.
  module Snapshot
    DETAILS = %w[title slug breadcrumb class_name layout_id status_id published_at].freeze
    DESIGNS = { "Layout" => %w[name content_type content], "Snippet" => %w[name filter_id content] }.freeze
    SHEET = %w[slug].freeze # the rest of a stylesheet or script is set by saving it
    NEW_PAGE = %w[parent_id].freeze # where it goes. Moving a page isn't a change
    ALL_DETAILS = (DETAILS + NEW_PAGE + DESIGNS.values.flatten).uniq.freeze
    FILES = "files".freeze # attached to the page, with the assets extension
    RECORDS = { "part" => :parts, "field" => :fields }.freeze
    NOT_KEPT = %w[id page_id created_at updated_at created_by_id updated_by_id lock_version].freeze

    module_function

    # Of something that isn't there yet, nothing.
    def of(page)
      return {} if page.nil?

      items = details(page).to_h { |name| [name, detail(page, name)] }
      record_kinds(page).each_key { |kind| records(page, kind).each { |key, record| items[key] = contents(record) } }
      items[FILES] = files(page) if files?(page)
      items
    end

    def sheet?(record) = record.is_a?(::Page) && !!record.try(:sheet?)
    def details(record) = DESIGNS[record.class.name] || (sheet?(record) ? SHEET : record.new_record? ? DETAILS + NEW_PAGE : DETAILS)

    def record_kinds(record)
      return {} unless record.is_a?(::Page)

      sheet?(record) ? RECORDS.slice("part") : RECORDS
    end

    # An item that isn't a part or a field, which a page always has.
    def detail?(key) = ALL_DETAILS.include?(key) || key == FILES

    # Makes the page as the second list has it, where that's different from
    # the first, without saving it.
    def apply(page, from, to)
      (from.keys | to.keys).each do |key|
        next if from[key] == to[key]

        if key == FILES then set_files(page, to[key])
        elsif ALL_DETAILS.include?(key) then set_detail(page, key, to[key])
        else set_record(page, key, to[key])
        end
      end
      page
    end

    def detail(page, name)
      value = page[name]
      case name
      when "class_name" then value.presence || "Page"
      when "published_at" then value&.utc&.iso8601(6)
      when "layout_id", "status_id", "parent_id" then value
      when "content" then value.to_s.gsub("\r\n", "\n")
      else value.to_s
      end
    end

    def set_detail(page, name, value)
      value = nil if name == "class_name" && value == "Page"
      page[name] = name == "published_at" && value ? Time.zone.parse(value) : value
    end

    def files?(page) = page.is_a?(::Page) && !sheet?(page) && !!page.class.reflect_on_association(:page_attachments)

    # As their ids, in the page's order.
    def files(page) = attached(page).map(&:asset_id).uniq

    def attached(page)
      page.page_attachments.to_a.reject(&:marked_for_destruction?).each_with_index.sort_by { |file, i| [file.position || Float::INFINITY, i] }.map(&:first)
    end

    # A file that's since been deleted can't be put back.
    def set_files(page, ids)
      return unless files?(page) && ids

      there = attached(page).group_by(&:asset_id)
      ids &= page.class.reflect_on_association(:page_attachments).klass.reflect_on_association(:asset).klass.where(id: ids).ids
      there.each { |id, files| files.drop(ids.include?(id) ? 1 : 0).each(&:mark_for_destruction) }
      ids.each_with_index do |id, i|
        file = there[id]&.first || page.page_attachments.build(asset_id: id)
        file.position = i + 1
      end
    end

    # Keyed by name, as Radius tags find them. A page can have two of one name.
    def records(page, kind)
      seen = Hash.new(0)
      page.public_send(RECORDS.fetch(kind)).to_a.reject(&:marked_for_destruction?).to_h do |record|
        count = seen[record.name] += 1
        ["#{kind}:#{record.name}#{"\t#{count}" if count > 1}", record]
      end
    end

    # Browsers send every line's end as two characters, and an empty choice as
    # empty text.
    def contents(record)
      record.attributes.except(*NOT_KEPT).as_json.to_h do |name, value|
        value = value.gsub("\r\n", "\n") if value.is_a?(String)
        value = value.presence if name.end_with?("_id", "_type")
        value = value.to_s if name == "content"
        [name, value]
      end
    end

    def set_record(page, key, contents)
      kind = key[/\A[^:]+/]
      record = records(page, kind)[key]
      # An extension that added to a page's parts may have been taken off.
      contents &&= contents.slice(*page.public_send(RECORDS.fetch(kind)).klass.column_names)
      if contents.nil?
        record&.mark_for_destruction
      elsif record
        record.assign_attributes(contents)
      else
        page.public_send(RECORDS.fetch(kind)).build(contents)
      end
    end
  end
end
