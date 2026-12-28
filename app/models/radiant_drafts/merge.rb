module RadiantDrafts
  # Puts a change onto the page as it is now, which may not be the page it was
  # made from. Each list is a Snapshot.
  #
  # An item only the change altered is taken from the change, and one only the
  # live page altered stays. Where both altered the same item, a person has to
  # choose: choices has "live" or "change" for each.
  class Merge
    CHOICES = %w[live change].freeze

    attr_reader :live, :choices

    def initialize(base:, live:, wanted:, choices: {})
      @base, @live, @wanted = base, live, wanted
      @choices = choices.to_h.select { |key, choice| clashes.include?(key) && CHOICES.include?(choice) }
    end

    # The items the change would make different on the live page.
    def changed = @changed ||= (@live.keys | @wanted.keys).select { @wanted[_1] != @base[_1] && @wanted[_1] != @live[_1] }

    def clashes = @clashes ||= changed.reject { @base[_1] == @live[_1] }
    def unresolved = clashes - @choices.keys
    def taken = changed.reject { @choices[_1] == "live" }

    # The page as it would be. A clash nobody has chosen for shows the change.
    def result
      taken.each_with_object(@live.dup) { |key, items| @wanted[key] ? items[key] = @wanted[key] : items.delete(key) }.then { _1.merge(blanks) }
    end

    def was(key) = @base[key]
    def now(key) = @live[key]
    def wanted(key) = @wanted[key]

    # The same for the same change on the same live page, so that nobody
    # approves something other than what they were shown.
    def fingerprint = Digest::SHA256.hexdigest([@base, @live, @wanted].to_json)

    private

    # Details are always there, even when they're empty.
    def blanks = Snapshot::DETAILS.intersection(taken).select { @wanted[_1].nil? }.to_h { [_1, nil] }
  end
end
