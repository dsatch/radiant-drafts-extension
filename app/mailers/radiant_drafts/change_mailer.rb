module RadiantDrafts
  # Says that a change is waiting, or has been decided. What's in the change
  # isn't in the email.
  class ChangeMailer < ActionMailer::Base
    def self.sender = Radiant::Config["email.address"].presence || default[:from].presence || ::User.where(admin: true).where.not(email: [nil, ""]).order(:id).pick(:email)

    def sent(change, user, address) = notice(change, user, address, "sent")
    def decided(change, author, address) = notice(change, author, address, change.state)

    private

    def notice(change, user, address, kind)
      locale = user.locale.presence || Radiant::Config["defaults.locale"].presence || I18n.default_locale
      I18n.with_locale(locale) do
        @change, @address, @kind = change, address, kind
        @site = Radiant::Config["site.title"].presence || Radiant::Config["admin.title"]
        subject = t("radiant_drafts.email.#{kind}.subject", page: change.page.title, name: change.author_name).squish
        mail(to: user.email, from: self.class.sender, subject: subject, template_name: "notice")
      end
    end
  end
end
