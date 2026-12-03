class CreateCatalogExternalIdentities < ActiveRecord::Migration[8.1]
  def change
    create_table :catalog_external_identities do |t|
      t.string :provider, null: false, limit: 40
      t.string :entity_kind, null: false, limit: 16
      t.string :external_id, null: false, limit: 255
      t.references :artist, foreign_key: true
      t.references :song, foreign_key: true
      t.references :recording, foreign_key: true
      t.references :release, foreign_key: true
      t.jsonb :evidence, null: false
      t.datetime :created_at, null: false

      t.index %i[provider entity_kind external_id], unique: true, name: "index_catalog_external_identities_on_provider_identity"
      t.check_constraint <<~SQL.squish, name: "catalog_external_identity_target_matches_kind"
        num_nonnulls(artist_id, song_id, recording_id, release_id) = 1 AND (
          (entity_kind = 'artist' AND artist_id IS NOT NULL) OR
          (entity_kind = 'song' AND song_id IS NOT NULL) OR
          (entity_kind = 'recording' AND recording_id IS NOT NULL) OR
          (entity_kind = 'release' AND release_id IS NOT NULL)
        )
      SQL
    end
  end
end
