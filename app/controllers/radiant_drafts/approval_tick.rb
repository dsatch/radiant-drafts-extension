module RadiantDrafts
  # Saves the tick on Radiant's user form, which only administrators open.
  # Prepended to Admin::UsersController, as Radiant's own update keeps only
  # the attributes it knows.
  module ApprovalTick
    def update
      user = params[:user]
      model.approves_changes = user[:approves_changes] if user.respond_to?(:key?) && user.key?(:approves_changes)
      super
    end
  end
end
