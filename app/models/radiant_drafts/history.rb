module RadiantDrafts
  # Keeps a version of a page each time it's saved, whatever saves it.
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

    # Before a page, or something on it, is changed. The first time in each
    # transaction the page is still as it was, so that's the time to see that
    # its last version is right, or begin its history.
    def note(page_id, new: false)
      return if page_id.nil? || !on? || noted.key?(page_id)

      noted[page_id] = Current.source || whoever
      transaction = ::Page.current_transaction
      transaction.after_rollback { noted.delete(page_id) }
      transaction.after_commit { keep(page_id, noted.delete(page_id)) }
      catch_up(page_id) unless new
    end

    def noted = Current.noted ||= {}

    def whoever
      user = UserActionObserver.current_user
      Source.new(how: "saved", user_id: user&.id, user_name: user&.name)
    end

    def catch_up(page_id)
      page = find(page_id) or return
      last = SavedVersion.about(page).newest.first
      now = Snapshot.of(page)
      if last.nil?
        add(page, now, nil, Source.new(how: "began"), created_at: page.updated_at || Time.current)
      else
        add(page, now, last, Source.new(how: "elsewhere"))
      end
    end

    # The page has been saved by now, so a fault here mustn't look as though
    # it hadn't. The next save catches up.
    def keep(page_id, source)
      SavedVersion.transaction do
        page = ::Page.lock.find_by(id: page_id)
        next if page.nil? || Snapshot.sheet?(page)

        forget_old(page) if add(page, Snapshot.of(page), SavedVersion.about(page).newest.first, source)
      end
    rescue StandardError => error
      Rails.logger.error("Keeping a version of page #{page_id}: #{error.class}: #{error.message}")
    end

    def find(page_id) = ::Page.find_by(id: page_id)&.then { _1 unless Snapshot.sheet?(_1) }

    def add(page, now, last, source, **extra)
      altered = SavedVersion.altered(last.contents, now) if last
      return if altered == []

      SavedVersion.create!(kind: "page", subject_id: page.id, altered: altered, contents: now, **source.to_h, **extra)
    end

    # A version is out of date from when the next was saved. Counting from
    # when it was saved itself would lose one from last year as soon as the
    # page had been saved a few times today.
    def forget_old(page)
      versions = SavedVersion.about(page)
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

    # All of a page's, and its decided changes, which have the same words.
    # History begins again when the page is next saved.
    def clear(page)
      SavedVersion.transaction do
        SavedVersion.about(page).delete_all
        Change.decided.about(page).delete_all
        ChangeSet.where.missing(:changes_in).delete_all
      end
    end

    # In ::Page.
    module Page
      extend ActiveSupport::Concern

      included do
        before_save { History.note(id) if persisted? && has_changes_to_save? }
        # Before Rails saves a new page's parts, which would say it was there
        # already.
        set_callback(:create, :after, -> { History.note(id, new: true) })
        after_destroy { SavedVersion.about(self).delete_all }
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
      def drafts_note_pages = [page_id_in_database, page_id].uniq.each { History.note(_1) }
      def drafts_going_with_page? = !!destroyed_by_association && destroyed_by_association.active_record <= ::Page
    end
  end
end
