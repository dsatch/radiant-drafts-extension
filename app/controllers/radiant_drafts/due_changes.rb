module RadiantDrafts
  # Puts approved changes on the site when their time has come: at the first
  # visit after it, to the site or to the Changes tab. The day's email about
  # assistants' suggestions is sent the same way.
  module DueChanges
    private

    def put_due_changes_live
      post = Post.new(request.protocol)
      Decision.put_due_live.each { |changes| post.held(changes.first.set || changes.first) }
      post.gathered if defined?(::RadiantAssistant)
    end
  end
end
