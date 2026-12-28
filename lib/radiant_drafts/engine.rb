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
      tab.add_item "Settings", "/admin/changes/settings"
    end

    # Ahead of Radiant's last route, which takes every address.
    initializer "radiant_drafts.routes" do |app|
      app.routes.prepend do
        scope "admin", module: "radiant_drafts/admin", as: "admin" do
          resource :change_settings, path: "changes/settings", controller: "settings", only: %i[show update]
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

    VIEWS = "radiant_drafts/admin".freeze
    ADMIN_REGIONS = [
      [:page, :form_top, "#{VIEWS}/pages/notices", {}],
      [:page, :form_bottom, "#{VIEWS}/pages/buttons", { after: "edit_buttons" }],
      [:user, :form, "#{VIEWS}/users/approves_changes", { after: "edit_roles" }],
      [:layout, :form_top, "#{VIEWS}/changes/design_notice", {}],
      [:snippet, :form_top, "#{VIEWS}/changes/design_notice", {}]
    ].freeze

    config.to_prepare do
      ::Page.include(SuggestiblePage) unless ::Page < SuggestiblePage
      ::Admin::PagesController.prepend(ChangesToPages) unless ::Admin::PagesController < ChangesToPages
      ::Admin::UsersController.prepend(ApprovalTick) unless ::Admin::UsersController < ApprovalTick
      ::ApplicationController.prepend(Asking) unless ::ApplicationController < Asking
      ::ApplicationHelper.prepend(TabCount) unless ::ApplicationHelper < TabCount
      Engine.guard
      Engine.define_settings
      Engine.add_admin_regions
    end

    def self.add_admin_regions(admin = ::Radiant::AdminUI.instance)
      ::RadiantSnippets::Engine.add_admin_regions(admin) if defined?(::RadiantSnippets::Engine) # whichever loads first
      ADMIN_REGIONS.each do |screen, region, partial, options|
        regions = admin.try(screen)&.edit or next
        regions.add(region, partial, options.dup) unless regions[region].include?(partial)
      end
    end

    # Each record that can change the site (Guard), with other extensions'
    # when they're installed.
    def self.guard
      { Guard::Page => ["Page"], Guard::OnPage => %w[PagePart PageField RadiantClipped::PageAttachment],
        Guard::Design => %w[Layout Snippet], Guard::Asset => ["RadiantClipped::Asset"],
        Guard::Access => ["RadiantReader::Permission"] }.each do |guard, names|
        names.filter_map(&:safe_constantize).each { |model| model.include(guard) unless model < guard }
      end
    end

    # What the settings are for, for screens that list them.
    def self.define_settings(definitions = ::Radiant::Config.definitions)
      { WHO_ASKS => "Who has to send changes for approval: nobody, limited (people who are neither administrators nor designers) or everybody (who can't approve)",
        EMAILS => "Emails people who can approve when a change is sent, and its author when it's decided",
        KEEP => "How many decided changes to keep for each page" }.each do |key, notes|
        next if definitions[key] && !definitions[key].empty?

        definitions[key] = ::Radiant::Config::Definition.new(notes: notes, definer: "radiant_drafts")
      end
    end
  end
end
