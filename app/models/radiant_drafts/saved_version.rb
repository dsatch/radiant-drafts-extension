module RadiantDrafts
  # A page, layout, snippet, stylesheet or script as one save left it. History
  # makes these.
  #
  # How says how it came about:
  #   saved      somebody saved the page
  #   approved   a change to it was approved
  #   undone     an approved change was undone
  #   restored   the page had been deleted, and was brought back
  #   began      the page as it was when its history began
  #   elsewhere  the page was found to be different from its last version, so
  #              something had changed it without Rails' callbacks
  class SavedVersion < ActiveRecord::Base
    self.table_name = "radiant_drafts_versions"

    HOWS = %w[saved approved undone restored began elsewhere].freeze

    # A Snapshot takes a fraction of the room like this.
    module Packed
      def self.dump(snapshot) = Zlib.deflate(snapshot.to_json)
      def self.load(packed) = packed && JSON.parse(Zlib.inflate(packed).force_encoding(Encoding::UTF_8))
    end

    serialize :contents, coder: Packed
    serialize :altered, coder: JSON

    validates :how, inclusion: { in: HOWS }

    scope :newest, -> { order(id: :desc) }
    scope :listed, -> { newest.select(column_names - %w[contents]) } # the contents can be long

    def self.about(record) = where(kind: Change.kind_of(record), subject_id: record.id)

    HOWS.each { |name| define_method(:"#{name}?") { how == name } }

    # The first of a page that was made after history began.
    def made_new? = altered.nil? && !began?

    def before = self.class.where(kind: kind, subject_id: subject_id, id: ...id).newest.first
    def after = self.class.where(kind: kind, subject_id: subject_id, id: (id + 1)..).order(:id).first
    def change = change_id && Change.find_by(id: change_id)

    # What this save did. None for the earliest that's kept, unless the page
    # was made then.
    def what_it_did
      return self.class.between({}, contents) if made_new?

      before&.then { self.class.between(_1.contents, contents) }
    end

    # For Preview, which draws changes as well.
    attr_accessor :subject

    def design? = kind != "page"
    def new_one? = false
    def set = nil
    def subject_or_new = subject
    def comparison = Merge.new(base: {}, live: contents, wanted: contents)

    # What has happened to the page since.
    def since(page) = self.class.between(contents, Snapshot.of(page))

    # The words, more or less. The rest of what a version has, such as an
    # address, status or name, changes more than what people read.
    WORDS = %w[title breadcrumb files content filter_id].freeze
    def self.words?(key) = !Snapshot.detail?(key) || WORDS.include?(key)

    # What the page could have back, by its key. Not a layout, type or files
    # that aren't there any more.
    def can_put_back(page)
      since(page).changed.select do |key|
        case key
        when "layout_id" then contents[key].nil? || ::Layout.exists?(contents[key])
        when "class_name" then ::Page.is_descendant_class_name?(contents[key])
        when Snapshot::FILES then contents[key].blank? || RadiantClipped::Asset.exists?(id: contents[key])
        else true
        end
      end
    end

    # The one on the page now, which there's no sense in deleting.
    def on_the_page?(page) = self.class.about(page).newest.pick(:id) == id && since(page).changed.empty?

    # Two Snapshots as a comparison, where nothing has to be chosen.
    def self.between(old, new)
      altered = altered(old, new)
      new = old.slice(*old.keys - altered).merge(new.slice(*altered))
      Merge.new(base: old, live: old, wanted: new)
    end

    # What's different, by its key. Something empty is the same as something
    # that isn't there, as when an extension has added its own to a page's parts.
    def self.altered(old, new) = (old.keys | new.keys).reject { tidy(old[_1]) == tidy(new[_1]) || (_1 == "published_at" && lost_time?(old[_1], new[_1])) }
    def self.tidy(item) = (item.is_a?(Hash) ? item.compact_blank : item).presence

    # Radiant's form has a page's date without its time, so the first save
    # after it's published sets the time to midnight. Nobody did that.
    def self.lost_time?(old, new)
      return false unless old && new

      old, new = Time.zone.parse(old), Time.zone.parse(new)
      new == new.beginning_of_day && old.to_date == new.to_date
    end
  end
end
