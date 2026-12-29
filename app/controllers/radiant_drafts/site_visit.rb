module RadiantDrafts
  # A visit to the site, which first puts any change that's due on it.
  # Prepended to Radiant's SiteController.
  module SiteVisit
    include DueChanges

    def show_page
      put_due_changes_live
      super
    end
  end
end
