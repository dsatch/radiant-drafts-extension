module RadiantDrafts
  # In Radiant's ApplicationController: says who's asking (Guard), and
  # explains a refusal.
  #
  # Only in the admin. The site's own pages are for readers, who can be
  # signed in to the admin as well, and what they may do there is decided
  # there.
  module Asking
    private

    def process_action(...)
      Current.asker = nil
      super
    ensure
      Current.asker = nil
    end

    # Here, and not in a rescue_from, as a controller with its own might not
    # have it. The log shows a refusal as one, and not as an error.
    def rescue_with_handler(exception, ...)
      return super unless exception.is_a?(Guard::Refused)

      self.response_body = nil
      drafts_refuse(exception.message)
      exception
    end

    def require_login
      super
      Current.asker = current_user if !performed? && RadiantDrafts.asks?(current_user)
    end

    # The page tree shows the text when a dragged page is refused.
    def drafts_refuse(message)
      return render(plain: message, status: :forbidden) if request.xhr? || %i[xml json js].include?(request.format&.symbol)

      flash[:error] = message
      redirect_to url_from(request.referer) || admin_pages_path, status: :see_other
    end
  end
end
