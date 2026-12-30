module RadiantDrafts
  # Keeps a version of a page, layout, snippet, stylesheet or script each time
  # it's saved, whatever saves it. Stylesheets and scripts are pages here.
  #
  # A save can be of the page and several of its parts, or of one part by
  # itself, or of hundreds of pages at once. So each record says which page is
  # about to change (note), and once all of it is in the database the page is
  # looked at as a whole (keep). A save that's taken back leaves nothing.
  module History
    KEEPING = "drafts.keep_history".freeze
    MONTHS = "drafts.history_months".freeze
    LEAST = "drafts.history_least".freeze

    # Who saved it, when it isn't simply whoever is logged in.
    Source = Struct.new(:how, :user_id, :user_name, :approved_by_name, :change_id, keyword_init: true)

    module_function

    def on? = Radiant::Config[KEEPING] != "false"

    # Every version is kept until it's been out of date for this long, and
    # then only the last few.
    def months = [Radiant::Config[MONTHS].presence&.to_i || 3, 0].max
    def least = [Radiant::Config[LEAST].presence&.to_i || 10, 1].max

    # Saves what the block does as the work of somebody else, such as the
    # author of a change that's being approved.
    def as(**source, &) = Current.set(source: Source.new(**source), &)

    # Before a page, or something on it, or a layout or snippet is changed. The
    # first time in each transaction it's still as it was, so that's the time
    # to see that its last version is right, or begin its history.
    def note(kind, id, new: false)
      thing = [kind, id]
      return if id.nil? || !on? || noted.key?(thing)

      noted[thing] = Current.source || whoever
      transaction = ::Page.current_transaction
      transaction.after_rollback { noted.delete(thing) }
      transaction.after_commit { keep(kind, id, noted.delete(thing)) }
      catch_up(kind, id) unless new
    end

    # Something new. Some databases can give it the number of a page that was
    # deleted, whose versions aren't its own.
    def begin(kind, record)
      SavedVersion.about(record).delete_all unless Current.source&.how == "restored"
      note(kind, record.id, new: true)
    end

    def noted = Current.noted ||= {}

    def whoever
      user = UserActionObserver.current_user
      Source.new(how: "saved", user_id: user&.id, user_name: user&.name)
    end

    def catch_up(kind, id)
      record = kind.constantize.find_by(id: id) or return
      last = SavedVersion.about(record).newest.first
      now = Snapshot.of(record)
      if last.nil?
        add(record, now, nil, Source.new(how: "began"), created_at: record.updated_at || Time.current)
      else
        add(record, now, last, Source.new(how: "elsewhere"))
      end
    end

    # It has been saved by now, so a fault here mustn't look as though it
    # hadn't. The next save catches up.
    def keep(kind, id, source)
      SavedVersion.transaction do
        record = kind.constantize.lock.find_by(id: id) or next
        forget_old(record) if add(record, Snapshot.of(record), SavedVersion.about(record).newest.first, source)
      end
      DeletedPage.forget_old
    rescue StandardError => error
      Rails.logger.error("Keeping a version of #{kind} #{id}: #{error.class}: #{error.message}")
    end

    def add(record, now, last, source, **extra)
      altered = SavedVersion.altered(last.contents, now) if last
      return if altered == []

      SavedVersion.create!(kind: Change.kind_of(record), subject_id: record.id, altered: altered, contents: now, **source.to_h, **extra)
    end

    # A version is out of date from when the next was saved. Counting from
    # when it was saved itself would lose one from last year as soon as the
    # page had been saved a few times today.
    def forget_old(record)
      versions = SavedVersion.about(record)
      times = versions.newest.pluck(:id, :created_at)
      old = times.each_cons(2).drop(least - 1).filter_map { |(_, replaced), (id, _)| id if replaced < months.months.ago }
      versions.where(id: old).delete_all if old.any?
    end

    # Takes one out, so that its words can't be read any more. What the next
    # one changed is then from the version before this.
    def delete(version)
      SavedVersion.transaction do
        after, before = version.after, version.before
        version.destroy!
        after.update!(altered: SavedVersion.altered(before.contents, after.contents)) if after && before
      end
    end

    # All of something's, and its decided changes, which have the same words.
    # History begins again when it's next saved.
    def clear(record)
      SavedVersion.transaction do
        SavedVersion.about(record).delete_all
        Change.decided.about(record).delete_all
        ChangeSet.where.missing(:changes_in).delete_all
      end
    end

    # In ::Page, ::Layout and ::Snippet.
    module Whole
      extend ActiveSupport::Concern

      included do
        kind = name
        before_save { History.note(kind, id) if persisted? && has_changes_to_save? }
        # Before Rails saves a new page's parts, which would say it was there
        # already.
        set_callback(:create, :after, -> { History.begin(kind, self) })
        # A deleted page's versions stay for as long as it can be brought back.
        before_destroy(prepend: true) { DeletedPage.keep(self) } if self <= ::Page
        after_destroy { SavedVersion.about(self).delete_all unless is_a?(::Page) && DeletedPage.exists?(page_id: id) }
      end
    end

    # In what belongs to a page: its parts, fields and files.
    module OnPage
      extend ActiveSupport::Concern

      included do
        before_save { drafts_note_pages if new_record? || has_changes_to_save? }
        before_destroy { drafts_note_pages unless drafts_going_with_page? }
      end

      private

      # Both, if it's being moved from one to another.
      def drafts_note_pages = [page_id_in_database, page_id].uniq.each { History.note("Page", _1) }
      def drafts_going_with_page? = !!destroyed_by_association && destroyed_by_association.active_record <= ::Page
    end
  end
end
