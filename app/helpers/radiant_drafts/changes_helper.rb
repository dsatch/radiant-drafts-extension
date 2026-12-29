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
      when "parent_id" then drafts_above(item)
      when "status_id" then Status.find(item)&.name.to_s
      when "class_name" then ::Page.descendants.find { _1.name == item }&.display_name || t("select.normal")
      when "published_at" then item ? l(Time.zone.parse(item), format: :long) : ""
      when Snapshot::FILES then drafts_files(item)
      else item.is_a?(Hash) ? drafts_record(item) : item.to_s
      end
    end

    def drafts_above(id) = ::Page.find_by(id: id)&.then { "#{_1.title} (#{_1.path})" } || t("radiant_drafts.gone_page")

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

    FORMS = { "page" => :page, "layout" => :layout, "snippet" => :snippet, "stylesheet" => :style, "javascript" => :script }.freeze

    # The form for what a change is to, or for something new.
    def drafts_form_path(change, **extra)
      form = FORMS.fetch(change.kind)
      return new_admin_page_child_path(change.wanted["parent_id"], **extra) if change.new_one? && !change.design?

      change.new_one? ? public_send(:"new_admin_#{form}_path", **extra) : public_send(:"edit_admin_#{form}_path", change.subject_id, **extra)
    end

    # A page's address, or what kind of thing it is.
    def drafts_kind(change)
      return change.new_one? ? t("radiant_drafts.new_page") : change.subject&.path.to_s unless change.design?

      t("radiant_drafts.kinds.#{change.kind}") + (" #{t('radiant_drafts.added')}" if change.new_one? && !change.undone?).to_s
    end

    def drafts_zone = ActiveSupport::TimeZone[RadiantDrafts.zone].name.split("/").last.tr("_", " ")
    def drafts_time(time) = l(time.in_time_zone(RadiantDrafts.zone), format: :timestamp)
    def drafts_time_value(time) = time&.in_time_zone(RadiantDrafts.zone)&.strftime("%Y-%m-%dT%H:%M")

    def drafts_state(change) = t("radiant_drafts.states.#{change.state}")

    def drafts_when(time) = time ? l(time, format: :timestamp) : ""
  end
end
