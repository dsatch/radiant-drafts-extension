module RadiantDrafts
  module Admin
    # The Changes tab.
    class ChangesController < ::ApplicationController
      include Notices

      before_action :not_kept
      before_action :find_change, except: :index
      before_action :require_approver, only: %i[approve decline undo put_back]

      rescue_from Change::Refused do |refused|
        redirect_to admin_change_path(@change), status: :see_other, flash: { error: refused.message }
      end
      # The page can't be saved as the change has it, such as when another page
      # has taken its address.
      rescue_from ActiveRecord::RecordInvalid do |invalid|
        redirect_to admin_change_path(@change), status: :see_other,
                                                flash: { error: t("radiant_drafts.refused.invalid", why: invalid.record.errors.full_messages.to_sentence) }
      end

      def index
        # Without the pages' text, which can be long.
        changes = Change.visible_to(current_user).select(Change.column_names - %w[base wanted before after]).includes(:page)
        @waiting = changes.waiting.order(:sent_at, :id)
        @later = changes.where(state: "later").order(updated_at: :desc)
        @decided = changes.decided.order(decided_at: :desc, id: :desc).limit(50)
      end

      def show
        return if @change.open?

        # What a decided change did, whatever has happened to the page since.
        @merge = @change.approved? || @change.undone? ? made : Merge.new(base: @change.base, live: @change.base, wanted: @change.wanted)
      end

      def undo
        @change.approved? ? render(:show) : redirect_to(admin_change_path(@change))
      end

      def preview
        merge = @change.open? ? @change.merge : made
        ::Page.transaction do
          draw(merge)
          raise ActiveRecord::Rollback
        end
        close_off
      rescue StandardError => error
        logger.error("Previewing change #{@change.id}: #{error.class}: #{error.message}")
        self.response_body = nil
        render plain: t("radiant_drafts.no_preview"), status: :ok
        close_off
      end

      def send_for_approval
        return head(:forbidden) unless @change.by?(current_user)

        tell_approvers(@change) if @change.send_for_approval
        said "sent"
      end

      def take_back
        return head(:forbidden) unless @change.by?(current_user)

        @change.take_back
        said "taken_back"
      end

      def approve
        approved = @change.approve(current_user, seen: params[:seen], choices: choices)
        tell_author(@change)
        said(approved ? "approved" : "kept_live")
      end

      def put_back
        @change.undo(current_user, seen: params[:seen], choices: choices)
        said "undone"
      end

      def decline
        @change.decline(current_user, params[:decision].to_s.strip)
        tell_author(@change)
        said "declined"
      end

      def destroy
        return head(:forbidden) unless @change.by?(current_user) && @change.open?

        @change.destroy
        redirect_to admin_changes_path, status: :see_other, notice: t("radiant_drafts.said.discarded")
      end

      private

      def not_kept = response.headers["Cache-Control"] = "no-store"
      def find_change = @change = Change.visible_to(current_user).find(params[:id])
      def require_approver = (head(:forbidden) unless RadiantDrafts.can_decide?(current_user, @change.page))
      def choices = params[:choices].is_a?(ActionController::Parameters) ? params[:choices].to_unsafe_h : {}
      def said(what) = redirect_to(admin_change_path(@change), status: :see_other, notice: t("radiant_drafts.said.#{what}"))
      def made = Merge.new(base: @change.before, live: @change.before, wanted: @change.after)

      # The comparison to show: of the change with the page, or of undoing it.
      helper_method def merge = @merge ||= action_name == "undo" ? @change.undo_merge : @change.merge
      helper_method def undoing? = action_name == "undo"

      # As Radiant's own preview draws a page, which is never saved.
      def draw(merge)
        page = ::Page.find(@change.page_id)
        live, result = Snapshot.of(page), merge.result
        attach(page, result[Snapshot::FILES]) if live[Snapshot::FILES] != result[Snapshot::FILES]
        page = page.becomes(::Page.descendant_class(result["class_name"])) if result["class_name"] != live["class_name"]
        Snapshot.apply(page, live, result)
        page.published_at ||= Time.current
        page.pagination_parameters = { page: 1, per_page: 50 }
        page.process(request, response)
        self.response_body = response.body
      end

      # Tags find a page's files in the database, so they're put there while
      # the page is drawn.
      def attach(page, ids)
        page.page_attachments.klass.where(page_id: page.id).delete_all
        rows = Array(ids).each_with_index.map { |id, i| { page_id: page.id, asset_id: id, position: i + 1 } }
        page.page_attachments.klass.insert_all(rows) if rows.any?
        page.page_attachments.reset
      end

      # The page has somebody else's words in it, shown to somebody who's
      # logged in and hasn't approved them. Nothing in it can run, send a form,
      # or open anything outside its frame.
      def close_off
        response.headers.delete("Location")
        response.headers["Content-Security-Policy"] = "sandbox allow-same-origin; script-src 'none'; form-action 'none'; object-src 'none'; frame-ancestors 'self'"
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["Cache-Control"] = "no-store"
        response.status = 200 if response.status.between?(300, 399)
      end
    end
  end
end
