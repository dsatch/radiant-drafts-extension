module RadiantDrafts
  # Sends emails about a change or a set of them from the admin.
  module Notices
    private

    def tell_approvers(item) = drafts_post.sent(item)
    def tell_author(item) = drafts_post.decided(item, by: current_user)

    # From the site's own setting if there is one, as a request can say it's
    # for any address.
    def drafts_post = Post.new(request.protocol, fallback: request.base_url)
  end
end
