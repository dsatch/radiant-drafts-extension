module RadiantDrafts
  module Admin
    # The history of a page, layout, snippet, stylesheet or script: its
    # versions, and what each save did. For whoever can edit it.
    class HistoryController < ::ApplicationController
      include ClosedOff

      before_action :not_kept
      before_action :find_record
      before_action :find_version, except: %i[index clear]
      before_action :require_administrator, only: %i[destroy clear]

      PER_PAGE = 20

      def index
        @versions = SavedVersion.about(@record).listed.paginate(page: params[:page].to_s.to_i.clamp(1, 10_000), per_page: PER_PAGE)
        @newest = SavedVersion.about(@record).newest.first
        @right = @newest&.since(@record)&.changed&.empty?
        @changes = RadiantDrafts.approvals? ? Change.visible_to(current_user).where(id: @versions.filter_map(&:change_id)).ids : []
      end

      def show
        @since = params[:compare] == "now"
        @merge = @since ? @version.since(@record) : @version.what_it_did
        @can_put_back = @since ? @version.can_put_back(@record) : []
      end

      # Of a layout and the like, on one of the pages that use it.
      def preview
        @version.subject = @record
        draw_closed_off(@version, on: params[:on])
      end

      def destroy
        return back_to_list(error: helpers.history_t("on_the_page", @record)) if @version.on_the_page?(@record)

        History.delete(@version)
        logger.info("Version #{@version.id} of #{params[:kind]} #{@record.id} was deleted by user #{current_user.id}")
        back_to_list(notice: t("radiant_drafts.history.deleted"))
      end

      def clear
        History.clear(@record)
        logger.info("The history of #{params[:kind]} #{@record.id} was deleted by user #{current_user.id}")
        back_to_list(notice: helpers.history_t("cleared", @record))
      end

      private

      def find_record
        kind = Change::KINDS.fetch(params[:kind]).safe_constantize # none if its extension isn't there
        raise ActiveRecord::RecordNotFound unless kind && History.on?

        @record = kind.find(params[:record_id])
        raise ActiveRecord::RecordNotFound unless Change.kind_of(@record) == params[:kind]

        head(:forbidden) unless RadiantDrafts.can_edit?(current_user, @record)
      end

      # Deleting is for good, and it's how words that shouldn't have been on the
      # site are taken out of reach.
      def require_administrator = (head(:forbidden) unless current_user.admin?)
      def back_to_list(**flash) = redirect_to(helpers.history_address(@record), status: :see_other, flash: flash)
      def find_version = @version = SavedVersion.about(@record).find(params[:id])
    end
  end
end
