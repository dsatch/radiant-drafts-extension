module RadiantDrafts
  # The forms for layouts, snippets, stylesheets and scripts, when they're used
  # for a change instead of the live one, or for a new one that waits.
  #
  # Prepended to Radiant's layouts controller, and other extensions' for the
  # rest. They let in only designers and administrators, so that limits this.
  module ChangesToDesigns
    extend ActiveSupport::Concern

    include KeepingChanges
    include GoingBack

    prepended { helper_method :drafts_base, :drafts_only? }

    def new
      return super unless params[:change]

      self.model = drafts_new
      open_change
      response_for :new
    end

    def edit
      open_change if params[:change]
      return unless params[:version].blank? || go_back

      super
    end

    def create
      return super unless drafts_wanted?

      # Without the empty part a new stylesheet's form begins with, as the
      # form sends its own.
      self.model = model_class.new
      model.parent_id = model_class.root&.id if model_class.respond_to?(:root)
      drafts_api_refused || keep_change
    end

    def update
      return super unless drafts_wanted?

      drafts_api_refused || keep_change
    end

    private

    def drafts_only? = !!Current.asker
    def drafts_wanted? = params[:drafts].present? || params[:drafts_change].present? || drafts_only?
    def drafts_new = model_class.respond_to?(:new_with_defaults) ? model_class.new_with_defaults : model_class.new
  end
end
