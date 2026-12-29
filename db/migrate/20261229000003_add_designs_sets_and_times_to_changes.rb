# Changes to layouts, snippets, stylesheets and scripts as well as pages, and
# new ones; changes sent and approved together; and a time to go live.
class AddDesignsSetsAndTimesToChanges < ActiveRecord::Migration[8.0]
  def change
    rename_column :radiant_drafts_changes, :page_id, :subject_id
    change_column_null :radiant_drafts_changes, :subject_id, true # when it's new

    change_table :radiant_drafts_changes do |t|
      t.string :kind, limit: 20, null: false, default: "page"
      t.string :title # for something new, which has no record to ask
      t.integer :set_id, index: true
      t.integer :decided_by_id
      t.datetime :go_live_at
      t.text :approval # what was approved, to go live later
      t.text :held # why it didn't go live when it was due
    end
    add_index :radiant_drafts_changes, %i[state go_live_at]

    create_table :radiant_drafts_sets do |t|
      t.string :name, null: false
      t.text :note
      t.integer :author_id, index: true
      t.string :author_name, limit: 100, null: false
      t.timestamps
    end
  end
end
