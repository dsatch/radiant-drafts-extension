module RadiantDrafts
  module Admin
    # Changes that are sent and decided together.
    class SetsController < ::ApplicationController
      include Deciding

      skip_before_action :find_item, only: :create

      def create
        into = ChangeSet.visible_to(current_user, params[:into]) if params[:into].present?
        return head(:forbidden) if into && !(into.by?(current_user) && into.later?)

        @item = ChangeSet.gather(current_user, Array(params[:ids]), name: params[:name].to_s.strip.presence || t("radiant_drafts.sets.unnamed"), into: into)
        said into ? "added" : "together"
      rescue Change::Refused => refused
        redirect_to admin_changes_path, status: :see_other, flash: { error: refused.message }
      end

      def show; end

      def update
        return head(:forbidden) unless @item.by?(current_user) && @item.open?

        @item.update!(name: params[:name].to_s.strip.presence || @item.name, note: params[:note].to_s.strip.presence)
        said "saved"
      end

      # Takes one out, or splits up the set. The changes themselves stay.
      def destroy
        return head(:forbidden) unless @item.by?(current_user) && @item.later?

        if params[:change]
          @item.changes_in.find(params[:change]).update!(set: nil)
          return said("taken_out") if @item.changes_in.reload.any?
        end
        @item.destroy!
        redirect_to admin_changes_path, status: :see_other, notice: t("radiant_drafts.said.split")
      end

      private

      def find_item
        @item = ChangeSet.visible_to(current_user, params[:id])
        @merges = undoing? || action_name == "show" ? comparisons : {}
      end

      # Each change beside the live page if there's something to decide, or
      # else what it did.
      def comparisons
        Change.with_subjects(@item.changes_in)
        return Decision.new(@item.changes_in.select(&:approved?)).merges({}, :undo_merge) if undoing?

        Decision.new(@item.changes_in).merges({}, :comparison)
      end

      def decision = Decision.new(@item.changes_in.select { _1.state == @item.state })
      def address = admin_change_set_path(@item)
      def choices = sent_choices.transform_values { _1.is_a?(Hash) ? _1 : {} }
    end
  end
end
