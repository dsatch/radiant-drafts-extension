module RadiantDrafts
  module Admin
    # Changes → Settings, for administrators.
    class SettingsController < ::ApplicationController
      require_role :admin, denied_url: { controller: "/radiant_drafts/admin/changes", action: "index" },
                           denied_message: "You must have administrative privileges to perform this action."

      def show = prepare

      def update
        keep = params[:keep].to_s.strip
        return refuse unless keep.match?(/\A\d{1,3}\z/) && keep.to_i.positive? && CHOICES.include?(params[:who_asks])

        Radiant::Config[WHO_ASKS] = params[:who_asks]
        Radiant::Config[EMAILS] = params[:emails] == "1" ? "true" : "false"
        Radiant::Config[KEEP] = keep.to_i.to_s
        redirect_to admin_change_settings_path, status: :see_other, notice: t("radiant_drafts.settings.saved")
      end

      private

      def prepare
        @who_asks, @emails, @keep = RadiantDrafts.who_asks, RadiantDrafts.emails?, RadiantDrafts.keep
        @approvers = ::User.where(admin: true).or(::User.where(approves_changes: true)).to_a
        @sender = ChangeMailer.sender
      end

      def refuse
        prepare
        @who_asks, @emails, @keep = params[:who_asks], params[:emails] == "1", params[:keep]
        flash.now[:error] = t("radiant_drafts.settings.wrong")
        render :show, status: :unprocessable_entity
      end
    end
  end
end
