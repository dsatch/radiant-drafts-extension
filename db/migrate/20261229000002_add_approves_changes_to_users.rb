# Radiant users who can approve changes, as well as the administrators.
class AddApprovesChangesToUsers < ActiveRecord::Migration[8.0]
  def change = add_column(:users, :approves_changes, :boolean, null: false, default: false)
end
