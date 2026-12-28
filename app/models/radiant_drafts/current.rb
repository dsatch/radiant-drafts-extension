module RadiantDrafts
  # The user making this admin request, if they're somebody who has to ask.
  class Current < ActiveSupport::CurrentAttributes
    attribute :asker
  end
end
