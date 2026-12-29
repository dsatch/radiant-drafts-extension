module RadiantDrafts
  module Admin
    # What the screens for one change and for a set share.
    module Deciding
      extend ActiveSupport::Concern

      include Notices
      include DueChanges

      included do
        before_action :not_kept
        before_action :put_due_changes_live
        before_action :find_item
        before_action :require_approver, only: %i[approve decline undo put_back unschedule]
        helper_method :undoing?

        rescue_from(Change::Refused) { |refused| back_with refused.message }
        # It can't be saved as the change has it, such as when another page
        # has taken its address.
        rescue_from(ActiveRecord::RecordInvalid) do |invalid|
          back_with t("radiant_drafts.refused.invalid", why: invalid.record.errors.full_messages.to_sentence)
        end
      end

      def undo = @item.approved? ? render(:show) : redirect_to(address)

      def send_for_approval
        return head(:forbidden) unless @item.by?(current_user)

        tell_approvers(@item) if @item.send_for_approval
        said "sent"
      end

      def take_back
        return head(:forbidden) unless @item.by?(current_user)

        @item.take_back
        said "taken_back"
      end

      def approve
        time = go_live_at
        return back_with(t("radiant_drafts.refused.time")) if time == :unclear

        decision.approve(current_user, seen: params[:seen], choices: choices, go_live_at: time)
        @item.reload
        tell_author(@item)
        said({ "approved" => "approved", "scheduled" => "scheduled" }.fetch(@item.state, "kept_live"))
      end

      def put_back
        decision.undo(current_user, seen: params[:seen], choices: choices)
        said "undone"
      end

      def decline
        decision.decline(current_user, params[:decision].to_s.strip)
        @item.reload
        tell_author(@item)
        said "declined"
      end

      def unschedule
        decision.unschedule
        said "unscheduled"
      end

      # When its author would like it to go live. Whoever approves decides.
      def time
        return head(:forbidden) unless @item.by?(current_user) && @item.open?

        time = go_live_at
        return back_with(t("radiant_drafts.refused.time")) if time == :unclear

        @item.changes_in.each { _1.update!(go_live_at: time) }
        said(time ? "time" : "no_time")
      end

      private

      # Nor can a preview take its frame to another site.
      def not_kept
        response.headers["Cache-Control"] = "no-store"
        response.headers["Content-Security-Policy"] = "frame-src 'self'" unless request.content_security_policy
      end

      def require_approver = (head(:forbidden) unless RadiantDrafts.can_decide?(current_user, @item))
      def undoing? = action_name == "undo"
      def said(what) = redirect_to(address, status: :see_other, notice: t("radiant_drafts.said.#{what}"))
      def back_with(error) = redirect_to(address, status: :see_other, flash: { error: error })
      def sent_choices = params[:choices].is_a?(ActionController::Parameters) ? params[:choices].to_unsafe_h : {}

      # As the browser's own date and time box sends it, in the site's time.
      def go_live_at
        return if params[:go_live_at].blank?

        ActiveSupport::TimeZone[RadiantDrafts.zone].strptime(params[:go_live_at].to_s.first(16), "%Y-%m-%dT%H:%M")
      rescue ArgumentError
        :unclear
      end
    end
  end
end
