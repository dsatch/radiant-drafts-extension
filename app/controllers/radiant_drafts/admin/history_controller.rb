module RadiantDrafts
  module Admin
    # A page's history: its versions, and what each save did. For whoever can
    # edit the page.
    class HistoryController < ::ApplicationController
      include ClosedOff

      before_action :not_kept
      before_action :find_page
      before_action :find_version, except: :index

      PER_PAGE = 20

      def index
        @versions = SavedVersion.about(@page).listed.paginate(page: params[:page].to_s.to_i.clamp(1, 10_000), per_page: PER_PAGE)
        @newest = SavedVersion.about(@page).newest.first
        @right = @newest&.since(@page)&.changed&.empty?
        @changes = Change.visible_to(current_user).where(id: @versions.filter_map(&:change_id)).ids
      end

      def show
        @since = params[:compare] == "now"
        @merge = @since ? @version.since(@page) : @version.what_it_did
      end

      def preview = draw_closed_off(@version)

      private

      def find_page
        @page = ::Page.find(params[:page_id])
        raise ActiveRecord::RecordNotFound if Snapshot.sheet?(@page)

        head(:forbidden) unless RadiantDrafts.can_edit?(current_user, @page)
      end

      def find_version = @version = SavedVersion.about(@page).find(params[:id])
    end
  end
end
