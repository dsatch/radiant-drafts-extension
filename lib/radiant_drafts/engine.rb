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
      tab.add_item "Deleted pages", "/admin/changes/deleted"
      tab.add_item "Settings", "/admin/changes/settings"
    end

    # What each kind of thing with a history is called in its addresses.
    HISTORIES = { "page" => "page", "layout" => "layout", "snippet" => "snippet", "stylesheet" => "style", "javascript" => "script" }.freeze

    # Ahead of Radiant's last route, which takes every address.
    initializer "radiant_drafts.routes" do |app|
      app.routes.prepend do
        scope "admin", module: "radiant_drafts/admin", as: "admin" do
          resource :change_settings, path: "changes/settings", controller: "settings", only: %i[show update]
          resources :deleted_pages, path: "changes/deleted", only: %i[index destroy] do
            put :bring_back, on: :member
          end
          deciding = lambda do
            get :undo
            put :undo, action: :put_back
            %i[send_for_approval take_back approve decline unschedule time].each { put _1 }
          end
          resources :change_sets, path: "changes/sets", controller: "sets", only: %i[create show update destroy] do
            member(&deciding)
          end
          HISTORIES.each do |kind, screen|
            resources :"#{screen}_history", path: "#{screen}s/:record_id/history", controller: "history", only: %i[index show destroy], defaults: { kind: kind } do
              get :preview, on: :member
              delete "/", action: :clear, as: :clear, on: :collection
            end
          end
          resources :changes, only: %i[index show destroy] do
            member(&deciding)
            get :preview, on: :member
          end
        end
      end
    end

    VIEWS = "radiant_drafts/admin".freeze
    ADMIN_REGIONS = [
      *%i[page layout snippet styles].flat_map do |screen| # scripts share the stylesheets'
        [[screen, :form_bottom, "#{VIEWS}/history/link", { after: "edit_timestamp" }],
         [screen, :form_top, "#{VIEWS}/history/going_back", {}], [screen, :form_top, "#{VIEWS}/forms/notices", {}], [screen, :form_bottom, "#{VIEWS}/forms/buttons", { after: "edit_buttons" }]]
      end,
      [:user, :form, "#{VIEWS}/users/approves_changes", { after: "edit_roles" }]
    ].freeze

    config.to_prepare do
      %w[Page Layout Snippet].filter_map(&:safe_constantize).each { _1.include(Suggestible) unless _1 < Suggestible }
      ::Admin::PagesController.prepend(ChangesToPages) unless ::Admin::PagesController < ChangesToPages
      %w[Admin::LayoutsController Admin::SnippetsController Admin::SheetResourceController].filter_map(&:safe_constantize).each do |controller|
        controller.prepend(ChangesToDesigns) unless controller < ChangesToDesigns
      end
      ::SiteController.prepend(SiteVisit) unless ::SiteController < SiteVisit
      ::Admin::UsersController.prepend(ApprovalTick) unless ::Admin::UsersController < ApprovalTick
      ::ApplicationController.prepend(Asking) unless ::ApplicationController < Asking
      ::ApplicationHelper.prepend(TabCount) unless ::ApplicationHelper < TabCount
      if defined?(::RadiantAssistant)
        Suggestions.register
        ::RadiantAssistant.singleton_class.prepend(Suggestions::Allowed) unless ::RadiantAssistant.singleton_class < Suggestions::Allowed
      end
      Engine.guard
      Engine.keep_history
      Engine.define_settings
      Engine.add_admin_regions
    end

    def self.add_admin_regions(admin = ::Radiant::AdminUI.instance)
      ::RadiantSnippets::Engine.add_admin_regions(admin) if defined?(::RadiantSnippets::Engine) # whichever loads first
      ::RadiantSheets::Engine.try(:add_admin_regions, admin) if defined?(::RadiantSheets::Engine)
      ADMIN_REGIONS.each do |screen, region, partial, options|
        regions = admin.try(screen)&.edit or next
        regions.add(region, partial, regions[region].include?(options[:after]) ? options.dup : {}) unless regions[region].include?(partial)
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

    # Each record that has a history, or makes up a page (History).
    def self.keep_history
      { History::Whole => %w[Page Layout Snippet], History::OnPage => %w[PagePart PageField RadiantClipped::PageAttachment] }.each do |history, names|
        names.filter_map(&:safe_constantize).each { |model| model.include(history) unless model < history }
      end
    end

    # What the settings are for, for screens that list them.
    def self.define_settings(definitions = ::Radiant::Config.definitions)
      { APPROVALS => "Lets changes wait for approval",
        History::KEEPING => "Keeps a version of each page every time it's saved",
        History::MONTHS => "How many months every version of a page is kept after it's replaced",
        History::LEAST => "How many of each page's versions are kept after that",
        WHO_ASKS => "Who has to send changes for approval: nobody, limited (people who are neither administrators nor designers) or everybody (who can't approve)",
        EMAILS => "Emails people who can approve when a change is sent, and its author when it's decided",
        KEEP => "How many decided changes to keep for each page",
        MOST_WAITING => "How many changes each assistant can have waiting at once" }.each do |key, notes|
        next if definitions[key] && !definitions[key].empty?

        definitions[key] = ::Radiant::Config::Definition.new(notes: notes, definer: "radiant_drafts")
      end
    end
  end
end
