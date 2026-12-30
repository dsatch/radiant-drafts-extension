module RadiantDrafts
  # Asker is the user making this admin request, if they're somebody who has to
  # ask. Source is who a save is by, if it isn't them, and noted is the pages
  # being saved, with who by (History).
  class Current < ActiveSupport::CurrentAttributes
    attribute :asker, :source, :noted
  end
end
