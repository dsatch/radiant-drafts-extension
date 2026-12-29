module RadiantDrafts
  # What somebody approving a change should look at closely: things in it that
  # do more than change words. It points them out, and can't be relied on to
  # find everything.
  class CloserLook
    RADIUS_TAGS = Radius::Scanner.new.scanner_regex("r")
    ADDRESS = %r{(?:https?:)?//([\w.-]+\.[a-z]{2,}|localhost)(?::\d+)?}i
    FINDS = {
      scripts: %r{<script\b|javascript:|<[^>]*\son[a-z]+\s*=}i,
      forms: /<form\b/i,
      embedded: /<(?:iframe|object|embed|base|link|meta)\b/i
    }.freeze

    # Characters that don't show, or that turn the words after them around.
    UNSEEN = /[\u00AD\u200B\u200E\u200F\u202A-\u202E\u2060-\u2064\u2066-\u2069\uFEFF\u{E0000}-\u{E007F}]/

    def initialize(merge, kind = "page")
      @merge, @kind = merge, kind
      @live, @result = merge.live, merge.result
    end

    # [[:links, "example.org"], [:address, "/old", "/new"], ...]
    def findings
      kinds = FINDS.filter_map { |kind, pattern| [kind] if more?(pattern) }
      kinds << [:tags, new_ones(RADIUS_TAGS).join("  ")] if new_ones(RADIUS_TAGS).any?
      kinds << [:links, new_hosts.join(", ")] if new_hosts.any?
      kinds << [:hidden] if more?(UNSEEN)
      kinds << [:script_file] if @kind == "javascript"
      kinds << [:renamed] if @live.any? && (altered?("name") || (@kind != "page" && altered?("slug")))
      kinds << [:address] if @live.any? && @kind == "page" && altered?("slug")
      kinds << [:type] if @live.any? && altered?("class_name")
      kinds << [:off_site] if @live["status_id"] == published && @result["status_id"] != published
      kinds << [:on_site] if @live["status_id"] != published && @result["status_id"] == published
      gone = (@live.keys - @result.keys).reject { Snapshot.detail?(_1) }.map { @live[_1]["name"] }
      kinds << [:removed, gone.join(", ")] if gone.any?
      kinds
    end

    private

    def published = Status[:published].id
    def altered?(key) = @live[key] != @result[key]

    def before = @before ||= @merge.taken.map { text(@live[_1]) }.join("\n")
    def after = @after ||= @merge.taken.map { text(@result[_1]) }.join("\n")
    def text(item) = item.is_a?(Hash) ? item.values.grep(String).join("\n") : (item unless item.is_a?(Array)).to_s

    def more?(pattern) = (matching(after, pattern) - matching(before, pattern)).any?

    # Whole scripts, as altering what's inside one matters as well.
    def matching(text, pattern)
      return text.scan(pattern) if pattern == UNSEEN
      return text.scan(/<[^>]*>?/).grep(pattern) unless pattern == FINDS[:scripts]

      text.scan(%r{<script\b.*?(?:</script>|\z)|<[^>]*>?|javascript:[^\s"'<>]*}mi).grep(pattern)
    end

    def new_ones(pattern) = found(after, pattern).tally.reject { |tag, count| found(before, pattern).count(tag) >= count }.keys
    def found(text, pattern) = text.gsub(pattern).to_a
    def new_hosts = (hosts(after) - hosts(before))
    def hosts(text) = text.scan(ADDRESS).flatten.map(&:downcase).uniq
  end
end
