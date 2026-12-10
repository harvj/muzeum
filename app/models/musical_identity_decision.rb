class MusicalIdentityDecision < ApplicationRecord
  belongs_to :entity, polymorphic: true
  belongs_to :user

  after_create_commit -> { RecordingResolution::Dashboard.invalidate(user_id) }, if: :personal?

  validates :entity_type, inclusion: { in: %w[Artist Release Recording] }
  validates :rationale, length: { maximum: 1000 }
  validate :valid_palette
  validate :valid_neutral_choice

  def self.latest_for(entries, stream: where(personal: false))
    entries.compact.group_by { |entry| entry.class.name }.each_with_object({}) do |(type, items), decisions|
      stream.where(entity_type: type, entity_id: items.map(&:id)).select("DISTINCT ON (entity_id) musical_identity_decisions.*")
        .order(:entity_id, id: :desc).each { |decision| decisions[[ type, decision.entity_id ]] = decision }
    end
  end

  def self.personal_for(entries, listener)
    latest_for(entries, stream: where(personal: true, user: listener))
  end

  def self.presentation_for(entries, listener: nil)
    entries = entries.compact
    credits = {}
    { "Recording" => [ RecordingArtist, :recording_id ], "Release" => [ ReleaseArtist, :release_id ] }.each do |type, (join, key)|
      ids = entries.select { |entry| entry.class.name == type }.map(&:id)
      next if ids.empty?

      join.where(key => ids).pluck(key, :artist_id).each do |entity_id, artist_id|
        (credits[[ type, entity_id ]] ||= []) << artist_id
      end
    end

    artists = Artist.where(id: credits.values.flatten.uniq).index_by(&:id)
    all = entries + artists.values
    decisions = latest_for(all)
    MusicalIdentity::AutomaticAssignment.shared_assignments(all.grep(Artist).uniq, decisions)
    decisions.merge!(personal_for(all, listener).select { |_, decision| decision.colors.present? || decision.neutral? }) if listener
    inherited = credits.filter_map do |key, ids|
      next if decisions[key]&.colors.present? || decisions[key]&.neutral?

      sources = ids.uniq.filter_map do |id|
        artists.fetch(id) if decisions[[ "Artist", id ]]&.colors.present?
      end
      palettes = sources.map { |artist| decisions.fetch([ "Artist", artist.id ]).effective_colors }.uniq
      [ key, { colors: palettes.first, artists: sources.sort_by { |artist| [ artist.name, artist.id ] } } ] if palettes.one?
    end.to_h

    [ decisions, inherited ]
  end

  def effective_colors
    colors.first(MusicalIdentity::Palette::MAX_COLORS)
  end

  def legacy_palette?
    colors.size > MusicalIdentity::Palette::MAX_COLORS
  end

  private

  def valid_neutral_choice
    errors.add(:neutral, "requires a personal decision with no colors") if neutral? && (!personal? || colors.present?)
  end

  def valid_palette
    unless colors.size <= MusicalIdentity::Palette::MAX_COLORS && colors.uniq == colors && (colors - MusicalIdentity::Palette::COLORS.keys).empty?
      errors.add(:colors, "must be distinct choices from the palette, with at most two colors")
    end
  end
end
