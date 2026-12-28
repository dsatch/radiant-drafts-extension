require "diff/lcs"
require "radiant_drafts/version"
require "radiant_drafts/engine"

# Changes to live pages that wait for somebody to approve them.
module RadiantDrafts
  # Who has to ask before the site changes, whether to send emails, and how
  # many decided changes to keep for each page, to undo or look back at.
  WHO_ASKS = "drafts.who_asks".freeze
  CHOICES = %w[nobody limited everybody].freeze
  EMAILS = "drafts.send_emails".freeze
  KEEP = "drafts.keep_changes".freeze

  module_function

  # Somebody who can approve changes: an administrator, or a user one has
  # ticked. They don't have to ask.
  def approver?(user) = !!user && (user.admin? || user.approves_changes?)

  # Approving puts a change on the site, so it needs a page they could edit.
  def can_decide?(user, page) = approver?(user) && can_edit?(user, page)

  # Whether somebody has to send their changes for approval.
  def asks?(user)
    return false if user.nil? || approver?(user)

    who_asks == "everybody" || (who_asks == "limited" && !user.designer?)
  end

  # With the page permissions extension, somebody who's neither an
  # administrator nor a designer edits only their reader groups' pages.
  def limited?(user) = !(user.admin? || user.designer?) && !!defined?(::RadiantPageReaderGroupPermissions)
  def can_edit?(user, page) = !limited?(user) || page.editable_by_reader?(::RadiantReader::Reader.for_user(user))

  def who_asks = CHOICES.find { _1 == Radiant::Config[WHO_ASKS] } || CHOICES.first
  def emails? = Radiant::Config[EMAILS] != "false"
  def keep = [Radiant::Config[KEEP].presence&.to_i || 10, 1].max

  # The page as it was when its form was opened goes out with the form, and
  # comes back with the change. It's signed, so that it can be believed.
  def sign(snapshot) = verifier.generate([Zlib.deflate(snapshot.to_json)].pack("m0"))

  def signed(text)
    packed = verifier.verified(text.to_s) and JSON.parse(Zlib.inflate(packed.unpack1("m0")))
  end

  def verifier = Rails.application.message_verifier("radiant_drafts/page")
end
