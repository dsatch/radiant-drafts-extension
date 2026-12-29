# Changes suggested by somebody's AI assistant.
class AddAssistantsToChanges < ActiveRecord::Migration[8.0]
  def up
    change_table :radiant_drafts_changes do |t|
      t.integer :assistant_id, index: true # the assistant extension's connection that made it
      t.datetime :announced_at # when people who can approve were emailed about it
    end
    change_column :radiant_drafts_changes, :author_name, :string, limit: 200, null: false
  end

  def down
    change_column :radiant_drafts_changes, :author_name, :string, limit: 100, null: false
    remove_column :radiant_drafts_changes, :announced_at
    remove_index :radiant_drafts_changes, :assistant_id
    remove_column :radiant_drafts_changes, :assistant_id
  end
end
