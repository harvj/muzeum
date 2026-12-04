class AddNativeListening < ActiveRecord::Migration[8.0]
  def up
    create_table :listening_captures do |table|
      table.references :user, null: false, foreign_key: true
      table.references :release, foreign_key: true
      table.references :previous, foreign_key: { to_table: :listening_captures }, index: { unique: true }
      table.string :request_key, null: false
      table.jsonb :evidence, null: false
      table.datetime :created_at, null: false
      table.index %i[user_id request_key], unique: true
    end
    add_reference :scrobbles, :listening_capture, foreign_key: true
    change_column_null :scrobbles, :lastfm_account_id, true
    add_check_constraint :scrobbles, <<~SQL.squish, name: "scrobbles_distinct_sources"
      (lastfm_account_id IS NOT NULL AND listening_capture_id IS NULL)
      OR (lastfm_account_id IS NULL AND listening_capture_id IS NOT NULL
        AND recording_id IS NOT NULL AND source_fingerprint IS NULL AND import_page_id IS NULL)
    SQL
    add_index :scrobbles, %i[user_id recording_id], where: "listening_capture_id IS NOT NULL", name: "index_native_plays_on_listener_and_recording"
    add_column :musical_identity_decisions, :personal, :boolean, null: false, default: false
    add_index :musical_identity_decisions, %i[user_id entity_type entity_id id], where: "personal", name: "index_personal_musical_identity_decisions"

    execute <<~SQL
      CREATE TRIGGER listening_capture_immutable
        BEFORE UPDATE OR DELETE ON listening_captures
        FOR EACH ROW EXECUTE FUNCTION muzeum_preserve_source();
      CREATE TRIGGER listening_capture_no_truncate
        BEFORE TRUNCATE ON listening_captures
        FOR EACH STATEMENT EXECUTE FUNCTION muzeum_preserve_source();

      CREATE FUNCTION muzeum_protect_native_play() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        IF TG_OP = 'UPDATE' AND
           (NEW.listening_capture_id IS DISTINCT FROM OLD.listening_capture_id OR
            (OLD.listening_capture_id IS NOT NULL AND NEW.recording_id IS DISTINCT FROM OLD.recording_id)) THEN
          RAISE EXCEPTION 'Native observation identity is immutable';
        END IF;
        IF NEW.listening_capture_id IS NOT NULL AND NOT EXISTS (
          SELECT 1 FROM listening_captures WHERE id = NEW.listening_capture_id AND user_id = NEW.user_id
        ) THEN
          RAISE EXCEPTION 'Native observation must belong to its capture owner';
        END IF;
        RETURN NEW;
      END; $$;

      CREATE TRIGGER protect_native_play BEFORE INSERT OR UPDATE ON scrobbles
        FOR EACH ROW EXECUTE FUNCTION muzeum_protect_native_play();
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "Native observation evidence requires a compatible reader"
  end
end
