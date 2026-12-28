require "radiant/extension"

module RadiantDrafts
  # Drafts as a Radiant extension (Rails engine): two more buttons on the page
  # form, and a Changes tab.
  class Engine < Rails::Engine
    include Radiant::Extension

    extension_name "Drafts"
    description    "Changes to live pages that wait for somebody to approve them."
    version        RadiantDrafts::VERSION
    url            "https://github.com/dsatch/radiant-drafts-extension"

    nav "Changes", after: "Content" do |tab|
      tab.add_item "Changes", "/admin/changes"
    end

    # Ahead of Radiant's last route, which takes every address.
    initializer "radiant_drafts.routes" do |app|
      app.routes.prepend do
        scope "admin", module: "radiant_drafts/admin", as: "admin" do
          resources :changes, only: %i[index show destroy] do
            member do
              get :preview
              get :undo
              put :undo, action: :put_back
              %i[send_for_approval take_back approve decline].each { put _1 }
            end
          end
        end
      end
    end

    FORM_REGIONS = [
      [:form_top, "radiant_drafts/admin/pages/notices", {}],
      [:form_bottom, "radiant_drafts/admin/pages/buttons", { after: "edit_buttons" }]
    ].freeze

    config.to_prepare do
      ::Page.include(SuggestiblePage) unless ::Page < SuggestiblePage
      ::Admin::PagesController.prepend(ChangesToPages) unless ::Admin::PagesController < ChangesToPages
      ::ApplicationHelper.prepend(TabCount) unless ::ApplicationHelper < TabCount
      Engine.add_admin_regions
    end

    def self.add_admin_regions(admin = ::Radiant::AdminUI.instance)
      FORM_REGIONS.each do |region, partial, options|
        admin.page.edit.add(region, partial, options.dup) unless admin.page.edit[region].include?(partial)
      end
    end
  end
end
