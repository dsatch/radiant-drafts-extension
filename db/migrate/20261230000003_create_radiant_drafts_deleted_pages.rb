# Pages that have been deleted, so that they can be brought back for a while.
class CreateRadiantDraftsDeletedPages < ActiveRecord::Migration[8.0]
  def change
    create_table :radiant_drafts_deleted_pages do |t|
      t.integer :page_id, null: false, index: { unique: true }
      t.integer :parent_id
      t.integer :top_id, index: true # the page here that this one was deleted with
      t.string :title, limit: 255
      t.text :path
      t.integer :user_id
      t.string :user_name, limit: 200 # kept if their login is removed
      t.binary :contents, limit: 16.megabytes - 1, null: false # compressed
      t.datetime :created_at, null: false, index: true
    end
  end
end
