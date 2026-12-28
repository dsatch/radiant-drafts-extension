module RadiantDrafts
  module ChangesHelper
    TAGS = { gone: :del, added: :ins }.freeze

    def drafts_label(key, item = nil)
      return t("radiant_drafts.details.#{key}") if Snapshot.detail?(key)

      kind, name = key.split(":", 2)
      t("radiant_drafts.#{kind}", name: item&.dig("name") || name.split("\t").first)
    end

    # An item in words: a layout's name rather than its number.
    def drafts_text(key, item)
      case key
      when "layout_id" then item ? Layout.find_by(id: item)&.name || t("radiant_drafts.gone_layout") : t("select.inherit")
      when "status_id" then Status.find(item)&.name.to_s
      when "class_name" then ::Page.descendants.find { _1.name == item }&.display_name || t("select.normal")
      when "published_at" then item ? l(Time.zone.parse(item), format: :long) : ""
      when Snapshot::FILES then drafts_files(item)
      else item.is_a?(Hash) ? drafts_record(item) : item.to_s
      end
    end

    # One to a line, so that they're compared one by one.
    def drafts_files(ids)
      files = RadiantClipped::Asset.where(id: ids).index_by(&:id)
      Array(ids).map { |id| files[id] ? [files[id].title, "(#{files[id].asset_file_name})"].join(" ") : t("radiant_drafts.gone_file") }.join("\n")
    end

    # A part's text, and anything else about it that has a value.
    def drafts_record(item)
      extra = item.except("name", "content").compact_blank.map { |name, value| "#{t("radiant_drafts.record.#{name}", default: name.humanize)}: #{value}" }
      [extra.join("\n").presence, item["content"]].compact.join("\n\n")
    end

    def drafts_marked(old, new)
      safe_join(Differences.between(old, new).map do |kind, text|
        next content_tag(:span, t("radiant_drafts.skipped", count: text), class: "skipped") if kind == :skipped

        TAGS[kind] ? content_tag(TAGS[kind], text) : text
      end)
    end

    def drafts_state(change) = t("radiant_drafts.states.#{change.state}")

    def drafts_when(time) = time ? l(time, format: :timestamp) : ""
  end
end
