class Song < ApplicationRecord
  has_many :publications, class_name: "SongPublication", dependent: :restrict_with_exception

  validates :title, :artist_credit, presence: true

  def recordings
    Recording.where(id: SongRecordingDecision.heads.where(song_id: id).select(:recording_id))
  end
end
