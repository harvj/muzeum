class Release < ApplicationRecord
  belongs_to :parent_release, class_name: "Release", optional: true
  has_many :sibling_releases, class_name: "Release", foreign_key: :parent_release_id, inverse_of: :parent_release,
    dependent: :restrict_with_exception

  has_many :release_configurations, dependent: :restrict_with_exception
  has_many :catalog_track_slots, dependent: :restrict_with_exception
  has_many :release_artists, -> { order(:position, :id) }, dependent: :destroy
  has_many :artists, through: :release_artists

  has_many :release_recordings, dependent: :destroy
  has_many :recordings, dependent: :destroy

  def self.member_recording_ids(releases)
    CatalogTrackSlot.where(release_id: releases).distinct.pluck(:recording_id)
  end

  enum :primary_type, {
    album: 0,
    ep: 1,
    single: 2,
    compilation: 3,
    standalone: 4
  }

  enum :secondary_type, {
    official: 0,
    live: 1,
    soundtrack: 2,
    remix: 4,
    reissue: 5
  }
end
