module RadiantDrafts
  module Admin
    # Changes → Settings, or Settings → Page history on a site where changes
    # don't wait for approval. For administrators.
    class SettingsController < ::ApplicationController
      require_role :admin, denied_url: { controller: "/radiant_drafts/admin/changes", action: "index" },
                           denied_message: "You must have administrative privileges to perform this action."

      # What the form calls each, its setting, and the least it can be.
      NUMBERS = { keep: [KEEP, 1], most_waiting: [MOST_WAITING, 1], months: [History::MONTHS, 0], least: [History::LEAST, 1] }.freeze
      TICKS = { emails: EMAILS, keep_history: History::KEEPING, approvals: APPROVALS }.freeze

      def show = prepare

      # Leaves alone whatever wasn't sent, such as what's for assistants when
      # that extension isn't there.
      def update
        numbers = NUMBERS.select { |name, _| params.key?(name) }.to_h { |name, (key, least)| [key, [params[name].to_s.strip, least]] }
        return refuse("wrong") unless CHOICES.include?(params[:who_asks]) && numbers.values.all? { |sent, least| sent.match?(/\A\d{1,3}\z/) && sent.to_i >= least }
        return refuse("undecided") if params[:approvals] == "0" && RadiantDrafts.approvals? && Change.where(state: %w[waiting scheduled]).exists?

        Radiant::Config[WHO_ASKS] = params[:who_asks]
        numbers.each { |key, (sent, _)| Radiant::Config[key] = sent.to_i.to_s }
        TICKS.each { |name, key| Radiant::Config[key] = (params[name] == "1").to_s if params.key?(name) || name == :emails }
        redirect_to admin_change_settings_path, status: :see_other, notice: t("radiant_drafts.settings.saved")
      end

      private

      def prepare
        @who_asks, @emails, @keep = RadiantDrafts.who_asks, RadiantDrafts.emails?, RadiantDrafts.keep
        @most_waiting, @approvals = RadiantDrafts.most_waiting, RadiantDrafts.approvals?
        @history = { on: History.on?, months: History.months, least: History.least }
        @approvers = ::User.where(admin: true).or(::User.where(approves_changes: true)).to_a
        @sender = ChangeMailer.sender
      end

      def refuse(why)
        prepare
        @who_asks, @emails, @keep = params[:who_asks], params[:emails] == "1", params[:keep]
        @most_waiting = params[:most_waiting] || @most_waiting
        @approvals = params[:approvals] == "1" if params.key?(:approvals)
        @history = { on: params[:keep_history] == "1", months: params[:months], least: params[:least] } if params.key?(:keep_history)
        flash.now[:error] = t("radiant_drafts.settings.#{why}")
        render :show, status: :unprocessable_entity
      end
    end
  end
end
