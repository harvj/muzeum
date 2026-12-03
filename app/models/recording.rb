class Recording < ApplicationRecord
  has_one :canonical_membership, class_name: "EffectiveRecordingMembership"
  has_one :latest_description_decision, -> { order(id: :desc) }, class_name: "RecordingDescriptionDecision"
  has_many :catalog_track_slots, dependent: :restrict_with_exception
  has_many :recording_artists, -> { order(:position, :id) }, dependent: :destroy
  has_many :artists, through: :recording_artists
  has_many :admitted_releases, -> { distinct }, through: :catalog_track_slots, source: :release

  has_many :release_recordings, dependent: :destroy
  has_many :releases, dependent: :destroy

  has_many :daily_listens, dependent: :destroy
  has_many :recording_surfaces, dependent: :destroy

  has_many :scrobbles

  def verified_release_membership?
    # Base and explicitly admitted additional tracks have catalog slots.
    # External appearances and retained configuration snapshots do not.
    admitted_releases.where.not(catalog_verified_at: nil).exists?
  end

  def effective_recording
    canonical_membership&.survivor || self
  end

  def canonical_duration_ms
    membership = canonical_membership
    membership ? membership.duration_ms : duration_ms
  end

  def version_description
    latest_description_decision&.description
  end

  validates :title, presence: true
  validates :mbid, presence: true
end
