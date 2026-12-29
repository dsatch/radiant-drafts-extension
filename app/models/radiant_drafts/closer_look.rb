module RadiantDrafts
  # What somebody approving a change should look at closely: things in it that
  # do more than change words. It points them out, and can't be relied on to
  # find everything.
  class CloserLook
    RADIUS_TAGS = Radius::Scanner.new.scanner_regex("r")
    # Browsers take \ for /, and don't mind how many follow http:.
    ADDRESS = %r{(?<web>\bhttps?:[\\/]*|\b[a-z][\w+.-]*:[\\/]{2}|(?<![\w:\\/])[\\/]{2})(?<host>[^\s"'<>\\/?#()]+)}i
    FINDS = {
      scripts: %r{<script\b|javascript:|data:(?:text|application)/|<.*[\s"'/]on[a-z]+\s*=}im,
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

    def before = @before ||= as_read(raw(@live))
    def after = @after ||= as_read(raw(@result))
    def raw(items) = @merge.taken.map { text(items[_1]) }.join("\n")

    # As a browser reads it: letters can be written as codes, and line ends
    # inside an address are left out.
    NAMED = { "colon" => ":", "sol" => "/", "bsol" => "\\", "period" => ".", "commat" => "@", "Tab" => "\t", "NewLine" => "\n", "lpar" => "(" }.freeze
    CODES = /&#x0*([0-9a-f]{1,6});?|&#0*([0-9]{1,7});?|&(#{NAMED.keys.join('|')});/i
    KEPT = [34, 39].freeze # quotes, which say where an address ends

    def as_read(text)
      decoded = text.gsub(CODES) do |code|
        next NAMED[$3] || code if $3

        number = $1 ? $1.hex : $2.to_i
        KEPT.include?(number) || number.zero? || number > 0x10FFFF || number.between?(0xD800, 0xDFFF) ? code : [number].pack("U")
      end
      decoded.gsub(/=\s*(?:"[^"]*"|'[^']*')/) { _1.delete("\t\r\n") }
    end
    def text(item) = item.is_a?(Hash) ? item.values.grep(String).join("\n") : (item unless item.is_a?(Array)).to_s

    def more?(pattern) = (matching(after, pattern) - matching(before, pattern)).any?

    # Whole scripts, as altering what's inside one matters as well.
    def matching(text, pattern)
      return text.scan(pattern) if pattern == UNSEEN

      # A > inside quotes doesn't end a tag, unless the quotes are unfinished.
      tags = text.scan(/<[^>]*>?/) | text.scan(/<(?:"[^"]*"|'[^']*'|[^>"'])*>?/)
      tags |= text.scan(%r{<script\b.*?(?:</script>|\z)|(?:javascript|data):[^\s"'<>]*}mi) if pattern == FINDS[:scripts]
      tags.grep(pattern)
    end

    # Radius reads the words as they're written.
    def new_ones(pattern)
      were = found(raw(@live), pattern).tally
      found(raw(@result), pattern).tally.reject { |tag, count| were.fetch(tag, 0) >= count }.keys
    end
    def found(text, pattern) = text.gsub(pattern).to_a
    def new_hosts = (hosts(after) - hosts(before))

    # What comes before an @ isn't where a link goes.
    def hosts(text)
      text.gsub(ADDRESS).filter_map do
        web, host = $~[:web], $~[:host].split("@").last.to_s.sub(/:\d*\z/, "").sub(/[.,;:!]+\z/, "").downcase
        host if host.present? && (web.match?(/\A[a-z]/i) || host.include?(".") || host == "localhost")
      end.uniq
    end
  end
end
