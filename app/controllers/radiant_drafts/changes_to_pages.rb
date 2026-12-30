module RadiantDrafts
  # Radiant's page form, when it's used for a change instead of the live page.
  # The change comes to the page's own address, so whatever limits who may
  # edit the page limits this too.
  #
  # Prepended to Admin::PagesController.
  module ChangesToPages
    extend ActiveSupport::Concern

    include KeepingChanges
    include GoingBack

    prepended { helper_method :drafts_base, :drafts_only? }

    def edit
      open_change if params[:change]
      return unless params[:version].blank? || go_back

      super
    end

    # A new page that an assistant has suggested.
    def new
      return super unless params[:change]

      @page = self.model = ::Page.new
      open_change
      response_for :new
    end

    # A form that has a change open never saves the live page, whichever button
    # was pressed.
    def update
      return keep_change if params[:drafts].present? || params[:drafts_change].present?
      return super unless Current.asker

      # Their form has no buttons that save the live page, but Return in one
      # of its boxes does.
      return drafts_api_refused || keep_change if drafts_only?
      return super unless sent_on_site?

      model.assign_attributes(SentPage.new(params[:page], model, Snapshot.of(model)).attributes)
      refuse_change("not_on_site_yet")
    end

    # A page made by somebody who has to ask starts as a draft (Guard), and
    # opens again so that they can send it.
    def create
      return keep_change if params[:drafts_change].present?
      return super unless Current.asker && sent_on_site?

      params[:continue] ||= "1"
      super
      flash[:notice] = t("radiant_drafts.said.began_as_draft") if model.persisted?
    end

    # Radiant asks whether to remove it permanently.
    def remove
      if History.on? && History.months.positive?
        flash.now[:notice] = t("radiant_drafts.deleted.can_come_back", months: t("radiant_drafts.deleted.months", count: History.months))
      end
      super
    end

    private

    # Whether this page can only be changed by asking.
    def drafts_only? = !!Current.asker && model.persisted? && Guard.on_site?(model.status_id_in_database)

    def sent_on_site?
      status = params.dig(:page, :status_id)
      status.present? && Guard.on_site?(status.to_i)
    end
  end
end
