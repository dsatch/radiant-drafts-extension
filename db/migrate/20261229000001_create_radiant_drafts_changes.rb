# Changes to pages, before and after somebody decides on them.
class CreateRadiantDraftsChanges < ActiveRecord::Migration[8.0]
  LONG = 16.megabytes - 1 # as a page part's content is

  def change
    create_table :radiant_drafts_changes do |t|
      t.integer :page_id, null: false
      t.integer :author_id, index: true
      t.string :author_name, limit: 100, null: false # kept if their login is removed
      t.string :edited_by_name, limit: 100
      t.string :state, limit: 20, null: false, default: "later", index: true
      t.text :note
      t.text :base, limit: LONG, null: false # the page when the change was started
      t.text :wanted, limit: LONG, null: false # the page with the change
      t.text :before, limit: LONG # the page just before it was approved
      t.text :after, limit: LONG # and just after
      t.datetime :sent_at
      t.string :decided_by_name, limit: 100
      t.text :decision
      t.datetime :decided_at
      t.string :undone_by_name, limit: 100
      t.datetime :undone_at
      t.timestamps
      t.index %i[page_id state]
    end
  end
end
