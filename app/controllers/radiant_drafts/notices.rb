module RadiantDrafts
  # Emails about a change. They never stop what was being done: the change is
  # already saved, and is on the Changes tab.
  module Notices
    private

    def tell_approvers(change)
      return unless RadiantDrafts.emails?

      ::User.where(admin: true).or(::User.where(approves_changes: true)).where.not(id: change.author_id).each do |user|
        next if user.email.blank? || !RadiantDrafts.can_decide?(user, change.page)

        send_notice(change) { ChangeMailer.sent(change, user, change_address(change)) }
      end
    end

    def tell_author(change)
      author = change.author
      return if !RadiantDrafts.emails? || author.nil? || author == current_user || author.email.blank?

      send_notice(change) { ChangeMailer.decided(change, author, change_address(change)) }
    end

    def send_notice(change)
      yield.deliver_now
    rescue StandardError => error
      logger.error("Emailing about change #{change.id}: #{error.class}: #{error.message}")
    end

    # From the site's own setting if there is one, as a request can say it's
    # for any address.
    def change_address(change)
      host = Radiant::Config["site.host"].to_s.sub(%r{\Ahttps?://}, "").delete_suffix("/")
      host.present? ? "#{request.protocol}#{host}#{admin_change_path(change)}" : admin_change_url(change)
    end
  end
end
