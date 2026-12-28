require "diff/lcs"
require "radiant_drafts/version"
require "radiant_drafts/engine"

# Changes to live pages that wait for somebody to approve them.
module RadiantDrafts
  # How many decided changes are kept for each page, to undo or look back at.
  KEEP = "drafts.keep_changes".freeze

  module_function

  def approver?(user) = !!user&.admin?

  def keep = [Radiant::Config[KEEP].presence&.to_i || 10, 1].max

  # The page as it was when its form was opened goes out with the form, and
  # comes back with the change. It's signed, so that it can be believed.
  def sign(snapshot) = verifier.generate([Zlib.deflate(snapshot.to_json)].pack("m0"))

  def signed(text)
    packed = verifier.verified(text.to_s) and JSON.parse(Zlib.inflate(packed.unpack1("m0")))
  end

  def verifier = Rails.application.message_verifier("radiant_drafts/page")
end
