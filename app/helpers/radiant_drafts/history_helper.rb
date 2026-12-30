module RadiantDrafts
  module HistoryHelper
    # Words about a thing's history, with what kind of thing it is.
    def history_t(key, record, **options) = t("radiant_drafts.history.#{key}", it: t("radiant_drafts.history.things.#{Change.kind_of(record)}"), **options)

    # The address of its history, of one version, or of what's done to them.
    def history_address(record, version = nil, what: nil, **options)
      route = [what, "admin", Engine::HISTORIES.fetch(Change.kind_of(record)), "history", ("index" unless version), "path"].compact.join("_")
      public_send(route, *[record.id, version].compact, **options)
    end

    # The form it's edited with.
    def history_form(record) = public_send(:"edit_admin_#{Engine::HISTORIES.fetch(Change.kind_of(record))}_path", record.id)

    # Who a version is by, and how it came about when that isn't an ordinary
    # save.
    def history_by(version)
      words = "radiant_drafts.history"
      return t("#{words}.hows.#{version.how}", name: version.user_name, approver: version.approved_by_name) unless version.saved?

      version.user_name || t("#{words}.nobody")
    end

    # Such as "body, sidebar, title and 2 more".
    def history_altered(version)
      return t("radiant_drafts.history.made", it: t("radiant_drafts.history.things.#{version.kind}")) if version.made_new?
      return "" if version.altered.nil?
      return t("radiant_drafts.history.no_difference") if version.altered.empty?

      names = version.altered.map { history_label(_1, version.kind) }
      return names.to_sentence if names.size <= 4

      [names.first(3).join(", "), t("radiant_drafts.affects.more", count: names.size - 3)].join(" ")
    end

    # A part by its name alone. A stylesheet or script has only the one.
    def history_label(key, kind)
      key = "content" if key == "part:body" && %w[stylesheet javascript].include?(kind)
      Snapshot.detail?(key) ? drafts_label(key).downcase : key.split(":", 2).last.split("\t").first
    end
  end
end
