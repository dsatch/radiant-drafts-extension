module RadiantDrafts
  # Who is emailed, and where the email's link goes. Emails never stop what was
  # being done: it's already saved, and is on the Changes tab.
  class Post
    def initialize(protocol, fallback: nil)
      host = Radiant::Config["site.host"].to_s.sub(%r{\Ahttps?://}, "").delete_suffix("/")
      @site = host.present? ? "#{protocol}#{host}" : fallback
    end

    def sent(item)
      item.changes_in.select(&:by_assistant?).each { _1.update_columns(announced_at: Time.current) } # sent by a person after all
      approvers(item).each { |user| deliver(item, user, "sent") }
    end

    GATHERED_AT = "drafts.assistants_emailed_at".freeze

    # What assistants have suggested, in one email a day at most. The person
    # whose assistant it is hears as well, if they can approve, as it may not
    # be what they asked for. Called as the site is visited, so it's quick when
    # there's nothing to send, and never stops a visit.
    def gathered
      new_ones = Change.waiting.where.not(assistant_id: nil).where(announced_at: nil)
      return unless new_ones.where(sent_at: ..1.hour.ago).exists? && RadiantDrafts.emails? # an hour, for the rest to be made
      return if Radiant::Config[GATHERED_AT].to_i > 1.day.ago.to_i

      Radiant::Config[GATHERED_AT] = Time.current.to_i.to_s
      # Each is only announced by the visit that marks it.
      ids = new_ones.order(:id).ids.select { |id| Change.where(id: id, announced_at: nil).update_all(announced_at: Time.current) == 1 }
      tell_about(Change.with_subjects(Change.where(id: ids).order(:id).to_a))
    rescue StandardError => error
      Rails.logger.error("Emailing about assistants' suggestions: #{error.class}: #{error.message}")
    end

    # Approved, but it couldn't go on the site when it was due. Its author may
    # be the only one who can approve.
    def held(item) = (approvers(item) | [item.author].compact_blank).each { |user| deliver(item, user, "held") }

    def decided(item, by:)
      deliver(item, item.author, item.state) if item.author && item.author != by
    end

    private

    def tell_about(changes)
      everybody.each do |user|
        theirs = changes.select { RadiantDrafts.can_decide?(user, _1) }
        next if theirs.empty? || user.email.blank?

        ChangeMailer.gathered(user, theirs.map { [_1, address(_1)] }).deliver_now
      rescue StandardError => error
        Rails.logger.error("Emailing about assistants' suggestions: #{error.class}: #{error.message}")
      end
    end

    def everybody = ::User.where(admin: true).or(::User.where(approves_changes: true))

    def approvers(item)
      everybody.where.not(id: item.author_id).select { RadiantDrafts.can_decide?(_1, item) }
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
