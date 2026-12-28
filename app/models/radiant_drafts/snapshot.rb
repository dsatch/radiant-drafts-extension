module RadiantDrafts
  # A page as a list of items that can be compared: its details, and each part
  # and field. What isn't here can't be in a change, and that's on purpose for
  # who may see or edit the page.
  module Snapshot
    DETAILS = %w[title slug breadcrumb class_name layout_id status_id published_at].freeze
    FILES = "files".freeze # attached to the page, with the assets extension
    RECORDS = { "part" => :parts, "field" => :fields }.freeze
    NOT_KEPT = %w[id page_id created_at updated_at created_by_id updated_by_id lock_version].freeze

    module_function

    def of(page)
      items = DETAILS.to_h { |name| [name, detail(page, name)] }
      RECORDS.each_key { |kind| records(page, kind).each { |key, record| items[key] = contents(record) } }
      items[FILES] = files(page) if files?(page)
      items
    end

    # An item that isn't a part or a field, which a page always has.
    def detail?(key) = DETAILS.include?(key) || key == FILES

    # Makes the page as the second list has it, where that's different from
    # the first, without saving it.
    def apply(page, from, to)
      (from.keys | to.keys).each do |key|
        next if from[key] == to[key]

        if key == FILES then set_files(page, to[key])
        elsif DETAILS.include?(key) then set_detail(page, key, to[key])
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
      when "layout_id", "status_id" then value
      else value.to_s
      end
    end

    def set_detail(page, name, value)
      value = nil if name == "class_name" && value == "Page"
      page[name] = name == "published_at" && value ? Time.zone.parse(value) : value
    end

    def files?(page) = !!page.class.reflect_on_association(:page_attachments)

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
