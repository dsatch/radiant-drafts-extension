module RadiantDrafts
  module Admin
    # Changes → Deleted pages, or Content → Deleted pages on a site where
    # changes don't wait for approval. For administrators.
    class DeletedPagesController < ::ApplicationController
      require_role :admin, denied_url: { controller: "/admin/pages", action: "index" },
                           denied_message: "You must have administrative privileges to perform this action."

      before_action :only_with_history
      before_action :find_deleted, except: :index
      rescue_from(Change::Refused) { |error| back_to_list(error: error.message) }
      rescue_from(ActiveRecord::RecordInvalid) { |error| back_to_list(error: t("radiant_drafts.deleted.refused.invalid", why: error.message)) }

      PER_PAGE = 20

      def index
        DeletedPage.forget_old
        @deleted = DeletedPage.tops.listed.paginate(page: params[:page].to_s.to_i.clamp(1, 10_000), per_page: PER_PAGE)
        @below = DeletedPage.where(top_id: @deleted.map(&:id)).order(:path).pluck(:top_id, :title).group_by(&:first).transform_values { _1.map(&:last) }
      end

      def bring_back
        done = @found.bring_back(current_user)
        logger.info("Deleted page #{@found.page_id} was brought back by user #{current_user.id}")
        said = [t("radiant_drafts.deleted.back", count: done.pages.size)]
        said << t("radiant_drafts.deleted.moved", parent: done.page.parent.title) if done.moved?
        said << t("radiant_drafts.deleted.renamed") if done.renamed?
        said << t("radiant_drafts.deleted.lost_groups", groups: done.lost_groups.to_sentence, count: done.lost_groups.size) if done.lost_groups.any?
        redirect_to edit_admin_page_path(done.page), status: :see_other, notice: said.join(" ")
      end

      def destroy
        @found.delete_for_good
        logger.info("Deleted page #{@found.page_id} was deleted for good by user #{current_user.id}")
        back_to_list(notice: t("radiant_drafts.deleted.gone"))
      end

      private

      def only_with_history = (raise ActiveRecord::RecordNotFound unless History.on?)
      def find_deleted = @found = DeletedPage.tops.find(params[:id])
      def back_to_list(**flash) = redirect_to(admin_deleted_pages_path, status: :see_other, flash: flash)
    end
  end
end
