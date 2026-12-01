class EffectiveRecordingMembership < ApplicationRecord
  self.primary_key = :recording_id

  belongs_to :recording
  belongs_to :survivor, class_name: "Recording"
  belongs_to :recording_reconciliation

  def self.ids_for(ids)
    mapping = where(recording_id: ids).pluck(:recording_id, :survivor_id).to_h
    ids.map { |id| mapping.fetch(id, id) }
  end

  def self.source_ids_for(ids)
    ids | where(survivor_id: ids).pluck(:recording_id)
  end

  def self.members_of(recording)
    membership = find_by(recording:)
    membership ? where(survivor_id: membership.survivor_id).pluck(:recording_id) : [ recording.id ]
  end

  def self.project_pairs(pairs)
    ids = pairs.map(&:last).uniq
    mapping = ids.zip(ids_for(ids)).to_h
    pairs.map { |key, id| [ key, mapping.fetch(id) ] }.uniq
  end

  def self.active?
    table_exists? && exists?
  end
end
