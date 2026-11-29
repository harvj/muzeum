class CreatePlayExclusions < ActiveRecord::Migration[8.1]
  def change
    create_table :play_exclusions do |table|
      table.references :user, null: false, foreign_key: true, index: false
      table.references :scrobble, null: false, foreign_key: true
      table.datetime :created_at, null: false
      table.index [ :user_id, :scrobble_id ], unique: true
    end
  end
end
