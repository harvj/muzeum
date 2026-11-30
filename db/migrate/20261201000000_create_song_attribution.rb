class CreateSongAttribution < ActiveRecord::Migration[8.1]
  def up
    create_table :songs do |t|
      t.string :title, null: false
      t.string :artist_credit, null: false
      t.timestamps
    end

    create_table :song_recording_decisions do |t|
      t.references :recording, null: false, foreign_key: true, index: false
      t.references :song, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.references :resolution_assessment, foreign_key: true
      t.references :predecessor, foreign_key: { to_table: :song_recording_decisions }, index: { unique: true }
      t.text :reason, null: false
      t.jsonb :evidence, null: false, default: {}
      t.datetime :created_at, null: false
      t.index [ :recording_id, :id ]
    end

    create_table :song_publications do |t|
      t.references :song, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.references :resolution_assessment, foreign_key: true
      t.string :title, null: false
      t.string :date, null: false
      t.string :url, null: false
      t.text :reason, null: false
      t.datetime :created_at, null: false
    end

    add_reference :resolution_decisions, :song, foreign_key: true, index: false
    add_check_constraint :resolution_decisions,
      "song_id IS NULL OR (mode = 'unresolved' AND recording_id IS NULL AND user_id IS NOT NULL)",
      name: "resolution_decisions_song_only"
    add_index :resolution_decisions, :song_id, where: "song_id IS NOT NULL"

    execute <<~SQL
      CREATE TRIGGER retain_song_recording_decisions BEFORE UPDATE OR DELETE
      ON song_recording_decisions FOR EACH ROW EXECUTE FUNCTION muzeum_preserve_source();
      CREATE TRIGGER retain_song_publications BEFORE UPDATE OR DELETE
      ON song_publications FOR EACH ROW EXECUTE FUNCTION muzeum_preserve_source();
      CREATE TRIGGER retain_truncate_song_publications BEFORE TRUNCATE
      ON song_publications FOR EACH STATEMENT EXECUTE FUNCTION muzeum_preserve_source();
      CREATE TRIGGER retain_truncate_song_recording_decisions BEFORE TRUNCATE
      ON song_recording_decisions FOR EACH STATEMENT EXECUTE FUNCTION muzeum_preserve_source();
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "Retain Song identities and attribution history during application rollback"
  end
end
