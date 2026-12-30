module RadiantDrafts
  module HistoryHelper
    # Who a version is by, and how it came about when that isn't an ordinary
    # save.
    def history_by(version)
      words = "radiant_drafts.history"
      return t("#{words}.hows.#{version.how}", name: version.user_name, approver: version.approved_by_name) unless version.saved?

      version.user_name || t("#{words}.nobody")
    end

    # Such as "body, sidebar, title and 2 more".
    def history_altered(version)
      return t("radiant_drafts.history.made") if version.made_new?
      return "" if version.altered.nil?
      return t("radiant_drafts.history.no_difference") if version.altered.empty?

      names = version.altered.map { history_label(_1) }
      return names.to_sentence if names.size <= 4

      [names.first(3).join(", "), t("radiant_drafts.affects.more", count: names.size - 3)].join(" ")
    end

    # A part by its name alone.
    def history_label(key) = Snapshot.detail?(key) ? drafts_label(key).downcase : key.split(":", 2).last.split("\t").first
  end
end
