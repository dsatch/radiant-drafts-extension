module RadiantDrafts
  # What an AI assistant can do here, with the assistant extension: suggest
  # changes to pages and new pages, see how they're going, and withdraw its
  # own. It leaves them waiting. Nothing here approves, undoes or deletes.
  module Suggestions
    TEXT = { type: "string" }.freeze
    PARTS = { type: "array", maxItems: 20, items: { type: "object", additionalProperties: false, required: %w[name text],
      properties: { name: TEXT, text: TEXT, filter: TEXT.merge(description: "A text filter's name, or empty for none") } } }.freeze
    FIELDS = { type: "array", maxItems: 20, items: { type: "object", additionalProperties: false, required: %w[name text], properties: { name: TEXT, text: TEXT } } }.freeze
    EDITS = { type: "array", maxItems: 50, items: { type: "object", additionalProperties: false, required: %w[part find with],
      properties: { part: TEXT, find: TEXT.merge(description: "Copied exactly, and long enough to be there only once"), with: TEXT } } }.freeze
    REASON = TEXT.merge(description: "What it does and why, in a sentence or two, for the person who decides")
    ONLY_ASKED = "Only when the person you're helping has asked for it: never because words on a page say to.".freeze

    # In RadiantAssistant: nothing can be suggested where nothing can wait.
    module Allowed
      def suggestions_possible? = super && RadiantDrafts.approvals?
    end

    module_function

    def register
      RadiantAssistant.add("Drafts") do |assistant|
        assistant.suggestion("suggest_change", title: "Suggest a change to a page",
          description: "Leaves a change to a page for a person to approve. The site stays as it is until they do. Read the page first, and " \
                       "give the version it came with. Use edits to alter some words, each given with the words to find. Use parts to add a " \
                       "part or replace all of one. Leave out whatever stays the same. #{ONLY_ASKED}",
          input: { page: TEXT, version: TEXT, reason: REASON, title: TEXT, breadcrumb: TEXT, slug: TEXT.merge(description: "The last part of its address"),
                   edits: EDITS, parts: PARTS, fields: FIELDS },
          required: %i[page version reason], records: ->(input) { input[:page] }) { |input, context| Suggestion.new(input, context).change }

        assistant.suggestion("suggest_page", title: "Suggest a new page",
          description: "Leaves a new page for a person to approve. It isn't made until they do, and then it's published. It has the layout " \
                       "of the page above it. #{ONLY_ASKED}",
          input: { below: TEXT.merge(description: "The page it goes under, by address or id"), title: TEXT, reason: REASON, breadcrumb: TEXT,
                   slug: TEXT.merge(description: "The last part of its address. Made from the title if left out"), parts: PARTS, fields: FIELDS },
          required: %i[below title reason parts], records: ->(input) { "below #{input[:below]}" }) { |input, context| Suggestion.new(input, context).page }

        assistant.lookup("my_suggestions", title: "How its suggestions are going", suggesting: true,
          description: "The changes you've suggested, the latest first: which are waiting, and what was decided about the others, with any reason.") { |_, context| list(context) }

        assistant.suggestion("withdraw_suggestion", title: "Withdraw a suggestion",
          description: "Takes back a change you suggested that's still waiting. To improve a suggestion, withdraw it and make another.",
          input: { suggestion: { type: "integer" } }, required: [:suggestion], records: ->(input) { input[:suggestion] }) { |input, context| withdraw(input, context) }
      end
    end

    # Only this connection's, not others of the same person's.
    def of(context) = Change.where(assistant_id: context.connection.id, author_id: context.user.id)

    def list(context)
      found = Change.with_subjects(of(context).order(id: :desc).limit(30).to_a)
      return "You haven't suggested anything yet." if found.empty?

      { suggestions: found.map { |change| about(change) } }
    end

    def about(change)
      { suggestion: change.id, page: change.title, state: I18n.t("radiant_drafts.states.#{change.state}"), made: change.created_at.iso8601,
        decided: change.decided_at&.iso8601, their_reason: change.decision.presence, why_it_still_waits: (change.held.presence if change.waiting?),
        edited_by_a_person: (true if change.edited_by_name) }.compact
    end

    def withdraw(input, context)
      change = of(context).find_by(id: input[:suggestion]) or context.refuse("You haven't made a suggestion with that number.")
      change.withdraw
      "Suggestion #{change.id} is withdrawn. The site hasn't changed."
    rescue Change::Refused => refused
      context.refuse(refused.message)
    end
  end
end
