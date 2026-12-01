class RecordingDescriptionDecision < ApplicationRecord
  belongs_to :recording
  belongs_to :user
  belongs_to :predecessor, class_name: "RecordingDescriptionDecision", optional: true
  validates :description, length: { maximum: 120 }, allow_nil: true

  def self.record!(user:, recording:, description:, expected:)
    recording.with_lock do
      head = where(recording:).order(id: :desc).first
      raise ActiveRecord::StaleObjectError.new(recording, "edit description") unless head&.id == expected

      create!(user:, recording:, predecessor: head, description: description.to_s.strip.presence)
    end
  end
end
