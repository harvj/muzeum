class CatalogExternalIdentity < ApplicationRecord
  TARGETS = { "artist" => Artist, "song" => Song, "recording" => Recording, "release" => Release }.freeze

  belongs_to :artist, optional: true
  belongs_to :song, optional: true
  belongs_to :recording, optional: true
  belongs_to :release, optional: true

  validates :provider, format: { with: /\A[a-z][a-z0-9_-]{0,39}\z/ }
  validates :entity_kind, inclusion: { in: TARGETS.keys }
  validates :external_id, presence: true, length: { maximum: 255 }

  after_create_commit -> { MusicalIdentity::AutomaticAssignment.schedule_new(artist) }, if: -> { provider == "musicbrainz" && entity_kind == "artist" }

  def entity
    public_send(entity_kind)
  end

  def readonly?
    persisted? || super
  end
end
