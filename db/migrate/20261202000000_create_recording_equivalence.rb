class CreateRecordingEquivalence < ActiveRecord::Migration[8.1]
  def change
    create_table :recording_reconciliations do |table|
      table.references :user, null: false, foreign_key: true
      table.references :reverses, foreign_key: { to_table: :recording_reconciliations }, index: { unique: true }
      table.jsonb :before_memberships, null: false
      table.jsonb :after_memberships, null: false
      table.jsonb :evidence, null: false
      table.text :reason, null: false
      table.datetime :created_at, null: false
    end
    create_table :effective_recording_memberships, id: false do |table|
      table.references :recording, null: false, foreign_key: true, index: { unique: true }
      table.references :survivor, null: false, foreign_key: { to_table: :recordings }
      table.references :recording_reconciliation, null: false, foreign_key: true
      table.integer :duration_ms
      table.check_constraint "duration_ms > 0", name: "positive_effective_recording_duration"
    end
    create_table :recording_description_decisions do |table|
      table.references :recording, null: false, foreign_key: true
      table.references :user, null: false, foreign_key: true
      table.references :predecessor, foreign_key: { to_table: :recording_description_decisions }, index: { unique: true }
      table.string :description, limit: 120
      table.datetime :created_at, null: false
    end
    reversible do |direction|
      direction.up do
        %w[recording_reconciliations recording_description_decisions].each do |name|
          execute "CREATE TRIGGER retain_#{name} BEFORE UPDATE OR DELETE ON #{name} FOR EACH ROW EXECUTE FUNCTION muzeum_preserve_source()"
          execute "CREATE TRIGGER retain_truncate_#{name} BEFORE TRUNCATE ON #{name} FOR EACH STATEMENT EXECUTE FUNCTION muzeum_preserve_source()"
        end
      end
    end
  end
end
