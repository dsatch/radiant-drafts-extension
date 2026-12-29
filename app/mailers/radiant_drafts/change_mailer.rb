module RadiantDrafts
  # Says that a change, or a set of them, is waiting, has been decided, or
  # couldn't go live. What's in it isn't in the email.
  class ChangeMailer < ActionMailer::Base
    def self.sender = Radiant::Config["email.address"].presence || default[:from].presence || ::User.where(admin: true).where.not(email: [nil, ""]).order(:id).pick(:email)

    def sent(item, user, address, kind = "sent") = notice(item, user, address, kind)
    def decided(item, user, address, kind = item.state) = notice(item, user, address, kind)

    # Several that assistants have suggested, each with its address.
    def gathered(user, listed)
      for_user(user) do
        @listed = listed
        @body = t("radiant_drafts.email.assistants.body", count: listed.size)
        mail(to: user.email, from: self.class.sender, subject: t("radiant_drafts.email.assistants.subject", count: listed.size))
      end
    end

    private

    def for_user(user, &)
      @site = Radiant::Config["site.title"].presence || Radiant::Config["admin.title"]
      I18n.with_locale(user.locale.presence || Radiant::Config["defaults.locale"].presence || I18n.default_locale, &)
    end

    def notice(item, user, address, kind)
      for_user(user) do
        @address = address
        @note = { "sent" => item.note, "held" => item.held, "declined" => item.decision }[kind]
        @note_label = t("radiant_drafts.email.#{kind == 'held' ? 'why' : 'note'}")
        words = "radiant_drafts.email.#{'set.' if item.is_a?(ChangeSet)}#{'your_assistant.' if item.try(:by_assistant?) && %w[approved scheduled declined].include?(kind)}#{kind}"
        about = { title: item.title, name: item.author_name, by: item.decided_by_name, count: item.changes_in.size,
                  time: (l(item.go_live_at.in_time_zone(RadiantDrafts.zone), format: :timestamp) if item.go_live_at) }
        @body = t("#{words}.body", **about)
        mail(to: user.email, from: self.class.sender, subject: t("#{words}.subject", **about).squish, template_name: "notice")
      end
    end
  end
end
