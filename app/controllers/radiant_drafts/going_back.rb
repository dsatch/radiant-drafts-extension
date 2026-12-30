module RadiantDrafts
  # Fills in a form from an earlier version. It's then an ordinary form:
  # nothing changes until it's saved, or sent for approval by somebody who has
  # to ask, and whatever limits those limits this.
  module GoingBack
    private

    # False when there was nothing to fill in.
    def go_back
      raise ActiveRecord::RecordNotFound unless History.on?

      @drafts_version = SavedVersion.about(model).find(params[:version])
      live = Snapshot.of(drafts_live)
      @drafts_back = @drafts_version.can_put_back(drafts_live) & Array.wrap(params[:items]).grep(String)
      if @drafts_back.empty?
        redirect_to helpers.history_address(drafts_live, @drafts_version, compare: "now"), flash: { error: t("radiant_drafts.history.tick_some") }
        return false
      end

      Snapshot.apply(model, live, live.except(*@drafts_back).merge(@drafts_version.contents.slice(*@drafts_back)))
      take_out_removed
      true
    end
  end
end
