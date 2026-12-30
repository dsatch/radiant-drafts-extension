# Each page as it was after each time it was saved.
class CreateRadiantDraftsVersions < ActiveRecord::Migration[8.0]
  def change
    create_table :radiant_drafts_versions do |t|
      t.string :kind, limit: 20, null: false, default: "page"
      t.integer :subject_id, null: false
      t.string :how, limit: 20, null: false
      t.integer :user_id
      t.string :user_name, limit: 200 # kept if their login is removed
      t.string :approved_by_name, limit: 100
      t.integer :change_id
      t.text :altered # what was different from the version before
      t.binary :contents, limit: 16.megabytes - 1, null: false # compressed
      t.datetime :created_at, null: false
      t.index %i[kind subject_id id]
    end
  end
end
