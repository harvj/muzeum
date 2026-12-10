class Artist < ApplicationRecord
  has_many :recording_artists, dependent: :destroy
  has_many :recordings, through: :recording_artists

  has_many :release_artists, dependent: :destroy
  has_many :releases, through: :release_artists

  after_create_commit -> { MusicalIdentity::AutomaticAssignment.schedule_new(self) }
  after_update_commit -> { MusicalIdentity::AutomaticAssignment.schedule_new(self) }, if: :saved_change_to_mbid?

  validates :name, presence: true
end
