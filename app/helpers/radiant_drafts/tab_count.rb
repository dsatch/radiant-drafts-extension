module RadiantDrafts
  # How many changes are waiting, on the Changes tab. A site that only keeps
  # histories has no such tab, and its settings are under Settings instead.
  # Prepended to Radiant's ApplicationHelper.
  module TabCount
    Counted = Class.new(SimpleDelegator) do
      def initialize(tab, count)
        super(tab)
        @count = count
      end

      def name = "#{I18n.t('radiant_drafts.title')} (#{@count})"
    end

    def nav_tabs
      return drafts_history_only(super) unless RadiantDrafts.approvals?
      return super unless RadiantDrafts.approver?(current_user)

      # A set is one thing to decide.
      count = Change.visible_to(current_user).waiting.pluck(:set_id, :id).uniq { |set, id| set || "change #{id}" }.size
      count.zero? ? super : super.map { |tab| tab.name == "Changes" ? Counted.new(tab, count) : tab }
    end

    private

    def drafts_history_only(tabs)
      tabs.reject { _1.name == "Changes" }.map do |tab|
        next tab unless tab.name == "Settings"

        tab.dup.tap { |settings| settings.add_item(I18n.t("radiant_drafts.settings.history"), "/admin/changes/settings") }
      end
    end
  end
end
