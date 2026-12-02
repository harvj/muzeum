class CreateMusicbrainzContributionDrafts < ActiveRecord::Migration[8.1]
  def change
    create_table :musicbrainz_contribution_drafts do |t|
      t.references :user, null: false, foreign_key: true
      t.references :scrobble, null: false, foreign_key: true
      t.jsonb :fields, null: false
      t.timestamps
    end
  end
end
