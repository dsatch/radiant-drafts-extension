module RadiantDrafts
  module Admin
    # A page's history: its versions, and what each save did. For whoever can
    # edit the page.
    class HistoryController < ::ApplicationController
      include ClosedOff

      before_action :not_kept
      before_action :find_page
      before_action :find_version, except: %i[index clear]
      before_action :require_administrator, only: %i[destroy clear]

      PER_PAGE = 20

      def index
        @versions = SavedVersion.about(@page).listed.paginate(page: params[:page].to_s.to_i.clamp(1, 10_000), per_page: PER_PAGE)
        @newest = SavedVersion.about(@page).newest.first
        @right = @newest&.since(@page)&.changed&.empty?
        @changes = RadiantDrafts.approvals? ? Change.visible_to(current_user).where(id: @versions.filter_map(&:change_id)).ids : []
      end

      def show
        @since = params[:compare] == "now"
        @merge = @since ? @version.since(@page) : @version.what_it_did
        @can_put_back = @since ? @version.can_put_back(@page) : []
      end

      def preview = draw_closed_off(@version)

      def destroy
        return back_to_list(error: t("radiant_drafts.history.on_the_page")) if @version.on_the_page?(@page)

        History.delete(@version)
        logger.info("Version #{@version.id} of page #{@page.id} was deleted by user #{current_user.id}")
        back_to_list(notice: t("radiant_drafts.history.deleted"))
      end

      def clear
        History.clear(@page)
        logger.info("The history of page #{@page.id} was deleted by user #{current_user.id}")
        back_to_list(notice: t("radiant_drafts.history.cleared"))
      end

      private

      def find_page
        @page = ::Page.find(params[:page_id])
        raise ActiveRecord::RecordNotFound if !History.on? || Snapshot.sheet?(@page)

        head(:forbidden) unless RadiantDrafts.can_edit?(current_user, @page)
      end

      # Deleting is for good, and it's how words that shouldn't have been on the
      # site are taken out of reach.
      def require_administrator = (head(:forbidden) unless current_user.admin?)
      def back_to_list(**flash) = redirect_to(admin_page_history_index_path(@page), status: :see_other, flash: flash)
      def find_version = @version = SavedVersion.about(@page).find(params[:id])
    end
  end
end
