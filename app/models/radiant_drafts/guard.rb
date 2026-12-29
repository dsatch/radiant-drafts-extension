module RadiantDrafts
  # Keeps somebody who has to ask from changing the site any other way, such
  # as by a page part's own address, by moving or deleting a page, or with
  # another extension's screens. It's in the records themselves, so that
  # there's no screen to forget.
  #
  # They can still make and change pages that aren't on the site.
  module Guard
    class Refused < StandardError; end

    OFF_SITE = [1, 50].freeze # Radiant's Draft and Reviewed

    module_function

    def on_site?(status_id) = !OFF_SITE.include?(status_id)
    def refuse(reason = "needs_approval") = raise(Refused, I18n.t("radiant_drafts.refused.#{reason}"))

    # A page somebody made themself that has never been on the site.
    def own?(page, user) = page.created_by_id_in_database == user.id && page.published_at_in_database.nil? && !on_site?(page.status_id_in_database)

    # In ::Page.
    module Page
      extend ActiveSupport::Concern

      included do
        before_validation :drafts_begin_off_site, on: :create
        before_save :drafts_guard_save
        before_destroy :drafts_guard_destroy, prepend: true # before its children go
      end

      private

      # A page they make, or copy, starts as a draft.
      def drafts_begin_off_site
        return unless Current.asker && Guard.on_site?(status_id) && !try(:sheet?)

        self.status_id = Status[:draft].id
        self.published_at = nil
      end

      def drafts_guard_save
        return unless Current.asker && (new_record? || has_changes_to_save?)

        Guard.refuse("design") if try(:sheet?)
        Guard.refuse if Guard.on_site?(status_id) || (persisted? && Guard.on_site?(status_id_in_database))
        # Whose page it is, which Radiant doesn't keep, and whether it's been
        # on the site.
        return self.created_by_id = Current.asker.id if new_record?

        restore_attributes(["created_by_id"]) if created_by_id_changed?
        self.published_at = published_at_in_database if published_at.nil?
      end

      def drafts_guard_destroy
        Guard.refuse("not_yours") if Current.asker && !Guard.own?(self, Current.asker)
      end
    end

    # In what belongs to a page: its parts, fields and files.
    module OnPage
      extend ActiveSupport::Concern

      included do
        before_save :drafts_guard_page
        before_destroy :drafts_guard_page
      end

      private

      # Both pages, if it's being moved from one to another.
      def drafts_guard_page
        return unless Current.asker

        statuses = ::Page.where(id: [page_id, page_id_in_database].compact).pluck(:status_id)
        Guard.refuse if statuses.any? { Guard.on_site?(_1) }
      end
    end

    # In the reader extension's records of which groups can see a page. A page
    # with none is open to everybody.
    module Access
      extend ActiveSupport::Concern

      included do
        before_save :drafts_guard_access
        before_destroy :drafts_guard_access
      end

      private

      def drafts_guard_access
        Guard.refuse("access") if Current.asker && permitted.is_a?(::Page) && Guard.on_site?(permitted.status_id)
      end
    end

    # In what's used all over the site, such as layouts.
    module Design
      extend ActiveSupport::Concern

      included do
        before_save { Guard.refuse("design") if Current.asker }
        before_destroy(prepend: true) { Guard.refuse("design") if Current.asker }
      end
    end

    # In the assets extension's files. They can add files, and look after the
    # ones they've added until those are on a live page.
    module Asset
      extend ActiveSupport::Concern

      included do
        before_update :drafts_guard_asset
        before_destroy :drafts_guard_asset, prepend: true
        prepend Limit
      end

      # The downloads extension's way to say who can open a file, which doesn't
      # save the record as others do.
      module Limit
        def limit(...)
          drafts_guard_asset
          super
        end
      end

      private

      def drafts_guard_asset
        return unless Current.asker
        return if created_by_id_in_database == Current.asker.id && pages.pluck(:status_id).none? { Guard.on_site?(_1) }

        Guard.refuse("file")
      end
    end
  end
end
