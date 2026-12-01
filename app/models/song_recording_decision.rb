class SongRecordingDecision < ApplicationRecord
  belongs_to :recording
  belongs_to :song, optional: true
  belongs_to :user
  belongs_to :resolution_assessment, class_name: "RecordingResolution::Assessment", optional: true

  validates :reason, presence: true, length: { maximum: 500 }

  def self.heads
    where(<<~SQL.squish)
      NOT EXISTS (
        SELECT 1 FROM song_recording_decisions newer
        WHERE newer.recording_id = song_recording_decisions.recording_id
          AND newer.id > song_recording_decisions.id
      )
    SQL
  end

  def self.record!(listener:, recording:, song:, reason:, expected_head:, assessment: nil, evidence: {})
    transaction do
      RecordingSourceDecision.lock!
      recording.lock!
      if song && heads.where(recording_id: EffectiveRecordingMembership.members_of(recording) - [ recording.id ])
          .where.not(song_id: [ nil, song.id ]).exists?
        raise ArgumentError, "Review the current Song association for the equivalent recordings first"
      end
      head = where(recording:).order(id: :desc).first
      raise ActiveRecord::StaleObjectError.new(recording, "change Song association") unless head&.id == expected_head

      create!(user: listener, recording:, song:, reason:, predecessor_id: head&.id,
        resolution_assessment: assessment, evidence:)
    end
  end
end
