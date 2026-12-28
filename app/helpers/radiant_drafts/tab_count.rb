module RadiantDrafts
  # How many changes are waiting, on the Changes tab. Prepended to Radiant's
  # ApplicationHelper.
  module TabCount
    Counted = Class.new(SimpleDelegator) do
      def initialize(tab, count)
        super(tab)
        @count = count
      end

      def name = "#{I18n.t('radiant_drafts.title')} (#{@count})"
    end

    def nav_tabs
      return super unless RadiantDrafts.approver?(current_user)

      count = Change.visible_to(current_user).waiting.count
      count.zero? ? super : super.map { |tab| tab.name == "Changes" ? Counted.new(tab, count) : tab }
    end
  end
end
