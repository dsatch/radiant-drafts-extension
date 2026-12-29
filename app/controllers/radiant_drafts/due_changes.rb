module RadiantDrafts
  # Puts approved changes on the site when their time has come: at the first
  # visit after it, to the site or to the Changes tab.
  module DueChanges
    private

    def put_due_changes_live
      Decision.put_due_live.each do |changes|
        Post.new(request.protocol).held(changes.first.set || changes.first)
      end
    end
  end
end
