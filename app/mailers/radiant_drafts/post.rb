module RadiantDrafts
  # Who is emailed, and where the email's link goes. Emails never stop what was
  # being done: it's already saved, and is on the Changes tab.
  class Post
    def initialize(protocol, fallback: nil)
      host = Radiant::Config["site.host"].to_s.sub(%r{\Ahttps?://}, "").delete_suffix("/")
      @site = host.present? ? "#{protocol}#{host}" : fallback
    end

    def sent(item) = approvers(item).each { |user| deliver(item, user, "sent") }

    # Approved, but it couldn't go on the site when it was due. Its author may
    # be the only one who can approve.
    def held(item) = (approvers(item) | [item.author].compact_blank).each { |user| deliver(item, user, "held") }

    def decided(item, by:)
      deliver(item, item.author, item.state) if item.author && item.author != by
    end

    private

    def approvers(item)
      ::User.where(admin: true).or(::User.where(approves_changes: true)).where.not(id: item.author_id).select { RadiantDrafts.can_decide?(_1, item) }
    end

    def deliver(item, user, kind)
      return if !RadiantDrafts.emails? || user.email.blank?

      ChangeMailer.public_send(kind == "sent" ? :sent : :decided, item, user, address(item), kind).deliver_now
    rescue StandardError => error
      Rails.logger.error("Emailing about change #{item.id}: #{error.class}: #{error.message}")
    end

    def address(item)
      routes = Rails.application.routes.url_helpers
      "#{@site}#{item.is_a?(ChangeSet) ? routes.admin_change_set_path(item) : routes.admin_change_path(item)}" if @site
    end
  end
end
