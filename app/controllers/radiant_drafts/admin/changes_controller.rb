module RadiantDrafts
  module Admin
    # The Changes tab.
    class ChangesController < ::ApplicationController
      include Deciding

      skip_before_action :find_item, only: :index
      before_action :not_in_set, only: %i[send_for_approval take_back approve decline unschedule time]

      PER_PAGE = 20

      def index
        # Without their text, which can be long.
        changes = Change.visible_to(current_user).select(Change.column_names - %w[base wanted before after approval]).includes(set: :changes_in)
        @lists = { "waiting" => changes.waiting.order(:sent_at, :id), "scheduled" => changes.scheduled.order(:go_live_at, :id),
                   "later" => changes.where(state: "later").order(updated_at: :desc) }.transform_values { rows(_1) }
        @lists["decided"] = decided(changes)
        @open_sets = ChangeSet.where(author_id: current_user.id).order(:name).select(&:later?)
      end

      def show = @merge = @change.comparison

      def preview
        Preview.new(@change, request, response).draw(params[:on])
        self.response_body = response.body
        close_off
      rescue StandardError => error
        logger.error("Previewing change #{@change.id}: #{error.class}: #{error.message}") unless error.is_a?(Preview::NothingToShow)
        self.response_body = nil
        render plain: t("radiant_drafts.#{error.is_a?(Preview::NothingToShow) ? 'nothing_to_preview' : 'no_preview'}"), status: :ok
        close_off
      end

      def destroy
        return head(:forbidden) unless @change.by?(current_user) && @change.open?
        return not_in_set if @change.set && @change.waiting?

        set = @change.set
        @change.destroy
        set.destroy if set && set.changes_in.reload.empty?
        redirect_to admin_changes_path, status: :see_other, notice: t("radiant_drafts.said.discarded")
      end

      private

      def find_item
        @item = @change = Change.visible_to(current_user).find(params[:id])
        @merge = @change.undo_merge if undoing? && @change.approved?
      end

      # A set as one row, where the first of its changes comes.
      def rows(changes) = Change.with_subjects(changes.to_a).map { _1.set&.visible_to?(current_user) ? _1.set : _1 }.uniq

      # A page of them, the latest first. A set counts as one.
      def decided(changes)
        row = Arel.sql("CASE WHEN set_id IS NULL THEN -radiant_drafts_changes.id ELSE set_id END")
        all = changes.decided.except(:select, :includes)
        total = all.distinct.count(row)
        page = params[:page].to_s.to_i.clamp(1, [(total / PER_PAGE.to_f).ceil, 1].max)
        WillPaginate::Collection.create(page, PER_PAGE, total) do |list|
          keys = all.group(row).order(Arel.sql("MAX(#{Change::SETTLED}) DESC, MAX(radiant_drafts_changes.id) DESC")).limit(PER_PAGE).offset(list.offset).pluck(row)
          sets, single = keys.partition(&:positive?)
          found = changes.decided.where(id: single.map(&:-@)).or(changes.decided.where(set_id: sets)).order(:id)
          list.replace(rows(found.sort_by { keys.index(_1.set_id || -_1.id) }))
        end
      end

      def not_in_set = (back_with(t("radiant_drafts.refused.in_set")) if @change.set)
      def decision = Decision.new([@change])
      def address = admin_change_path(@change)
      def choices = { @change.id.to_s => sent_choices }

      # The page has somebody else's words in it, shown to somebody who's
      # logged in and hasn't approved them. Nothing in it can run, send a form,
      # or open anything outside its frame.
      def close_off
        response.headers.delete("Location")
        response.headers["Content-Security-Policy"] = "sandbox allow-same-origin; script-src 'none'; form-action 'none'; object-src 'none'; frame-ancestors 'self'"
        # A picture's address could carry what an assistant has read to another
        # site, as soon as somebody looks at the preview.
        response.headers["Content-Security-Policy"] += "; default-src 'self' data: 'unsafe-inline'" if @change.changes_with.any?(&:by_assistant?)
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["Cache-Control"] = "no-store"
        response.status = 200 if response.status.between?(300, 399)
      end
    end
  end
end
