module RadiantDrafts
  # Whether somebody may put a change on the site, given what they may change
  # themself. An administrator's change can have things in it that others
  # can't add, and undoing one could put them back.
  class Reach
    TAGS = CloserLook::RADIUS_TAGS

    def initialize(user, merge)
      @user, @merge = user, merge
      @live, @result = merge.live, merge.result
    end

    def allowed? = @user.admin? || (!access_fields? && !(RadiantDrafts.limited?(@user) && (tags? || locked?)))

    private

    # The membership manager's fields that say who a group's admins are.
    def access_fields?
      limits = "RadiantMembershipManager::Admin::AccessFieldLimits".safe_constantize or return false
      @merge.taken.any? { |key| key.start_with?("field:") && limits.access_field?((@live[key] || @result[key])["name"]) }
    end

    def tags? = @merge.taken.any? { |key| key.start_with?("part:") && tags(@live[key]) != tags(@result[key]) }
    # Parts only administrators and designers can change, in the page
    # permissions extension.
    def locked? = @merge.taken.any? { |key| key.start_with?("part:") && [@live[key], @result[key]].any? { _1&.fetch("admins_only", nil) } }
    def tags(part) = part ? part["content"].to_s.gsub(TAGS).to_a : []
  end
end
