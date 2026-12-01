class RecordingReconciliation < ApplicationRecord
  belongs_to :user
  belongs_to :reverses, class_name: "RecordingReconciliation", optional: true
  validates :reason, presence: true, length: { maximum: 500 }

  def self.writes_enabled?
    ENV["MUZEUM_RECORDING_RECONCILIATION_WRITES"] == "1" || Rails.env.test?
  end

  def self.preview(recordings)
    ids = recordings.flat_map { |recording| EffectiveRecordingMembership.members_of(recording) }.uniq.sort
    members = Recording.where(id: ids).order(:created_at, :id).to_a
    projection = EffectiveRecordingMembership.where(recording_id: ids).order(:recording_id).map do |row|
      row.attributes.slice("recording_id", "survivor_id", "duration_ms", "recording_reconciliation_id")
    end
    song_heads = SongRecordingDecision.heads.where(recording_id: ids).order(:recording_id).pluck(:recording_id, :id, :song_id)
    durations = members.to_h do |member|
      proposed = projection.find { |row| row["recording_id"] == member.id && row["survivor_id"] == member.id }
      [ member.id, proposed ? proposed["duration_ms"] : member.duration_ms ]
    end
    slots = CatalogTrackSlot.joins(:release).where(recording_id: ids).where.not(releases: { catalog_verified_at: nil })
      .order(:id).map { |slot| slot.attributes.slice("id", "recording_id", "release_id", "source_recording_mbid",
        "track_mbid", "duration_ms", "source_artist_credit", "medium", "position", "edition_mbid") }
    token = Digest::SHA256.hexdigest([ ids, projection, song_heads, durations, slots ].to_json)
    { members:, projection:, song_heads:, durations:, slots:, token: }
  end

  def self.reconcile!(user:, recordings:, survivor_id:, duration_source_id:, reason:, expected:)
    raise ArgumentError, "Recording reconciliation is unavailable" unless writes_enabled?

    transaction do
      RecordingSourceDecision.lock!
      review = preview(recordings)
      validate_preview!(review, expected)
      members = review.fetch(:members)
      ids = members.map(&:id)
      groups = ids.map do |id|
        review.fetch(:projection).find { |row| row["recording_id"] == id }&.fetch("survivor_id") || id
      end
      unless groups.uniq.many? && ids.include?(survivor_id) && ids.include?(duration_source_id) &&
          members.all?(&:verified_release_membership?)
        raise ArgumentError, "Choose recordings from separate verified catalog identities"
      end
      if review.fetch(:song_heads).filter_map(&:last).uniq.many?
        raise ArgumentError, "These recordings belong to different Songs. Review their Song associations first."
      end

      duration_ms = review.fetch(:durations).fetch(duration_source_id)
      after = ids.map { |id| { "recording_id" => id, "survivor_id" => survivor_id, "duration_ms" => duration_ms } }
      event = create!(user:, reason:, before_memberships: review.fetch(:projection), after_memberships: after,
        evidence: { "duration_source_id" => duration_source_id, "recordings" => members.map { |recording| recording.attributes.slice("id", "mbid", "title", "duration_ms") },
          "song_heads" => review.fetch(:song_heads),
          "verified_slots" => review.fetch(:slots) })
      replace_projection!(ids, after, event:)
      event
    end
  end

  def reverse!(user:, reason:, expected:)
    raise ArgumentError, "Recording reconciliation is unavailable" unless self.class.writes_enabled?

    self.class.transaction do
      RecordingSourceDecision.lock!
      ids = after_memberships.pluck("recording_id")
      review = self.class.preview(Recording.where(id: ids).to_a)
      self.class.validate_preview!(review, expected)
      active = EffectiveRecordingMembership.where(recording_id: ids)
      unless reverses_id.nil? && active.count == ids.size && active.where.not(recording_reconciliation: self).none?
        raise ArgumentError, "Reverse the more recent reconciliation first"
      end

      event = self.class.create!(user:, reason:, reverses: self, before_memberships: review.fetch(:projection),
        after_memberships: before_memberships, evidence: { "reversed_reconciliation_id" => id })
      self.class.replace_projection!(ids, before_memberships)
      event
    end
  end

  def self.validate_preview!(review, expected)
    unless ActiveSupport::SecurityUtils.secure_compare(review.fetch(:token), expected.to_s)
      raise ActiveRecord::StaleObjectError.new(new, "confirm recording reconciliation")
    end
  end

  def self.replace_projection!(ids, rows, event: nil)
    EffectiveRecordingMembership.where(recording_id: ids).delete_all
    rows.each do |row|
      attributes = event ? row.merge("recording_reconciliation_id" => event.id) : row
      EffectiveRecordingMembership.create!(attributes)
    end
  end
end
