module RecordingResolution
  class LocalCandidates
    LIMIT = 25

    def self.call(surface)
      title = DiscoveryTitle.key(surface.track)
      interpretation = TitleInterpretation.call(surface.track)
      base = interpretation["base_title"] if TitleInterpretation.mastering_only?(interpretation)
      titles = [ surface.track.to_s.downcase, title, DiscoveryTitle.key(base) ].reject(&:blank?)
      titles = titles.flat_map { |value| [ value, value.tr("'", "’") ] }.uniq
      named = CanonicalCatalog::Names.revisions(Recording).where("lower(evidence->>'name') IN (?)", titles).select(:entity_id)
      rows = Recording.where("lower(title) IN (?)", titles).or(Recording.where(id: named)).order(:id).limit(LIMIT).includes(:artists).to_a
      recording_associations = provider_ids("recording", rows.reject(&:mbid?).map(&:id))
      artist_associations = provider_ids("artist", rows.flat_map { |recording| recording.artists.reject(&:mbid?).map(&:id) }.uniq)
      direct = rows.map do |recording|
        {
          "id" => recording.mbid || recording_associations[recording.id], "title" => recording.title, "length" => recording.duration_ms,
          "resolution_candidate_source" => "local_catalog",
          "artist-credit" => recording.artists.map { |artist|
            { "name" => artist.name, "artist" => { "id" => artist.mbid || artist_associations[artist.id], "name" => artist.name } }
          }
        }
      end
      context = release_candidates(surface, rows.map(&:id)).uniq { |candidate| candidate["id"] }.index_by { |candidate| candidate["id"] }
      direct = direct.map { |candidate| candidate.merge(context.delete(candidate["id"]) || {}) }
      (direct + context.values).first(LIMIT)
    end

    def self.release_candidates(surface, recording_ids)
      return [] if surface.album.blank?

      Release.where.not(catalog_verified_at: nil)
        .where(title: [ surface.album, DiscoveryTitle.album_base(surface.album) ].uniq,
          id: CatalogTrackSlot.where(recording_id: recording_ids).select(:release_id))
        .order(:id).limit(4).flat_map do |release|
        tracklist = ReleaseTracklist.new(release)
        matching = tracklist.slots.select do |slot|
          [ slot.title, slot.recording.title ].any? { |title| DiscoveryTitle.match?(title, surface.track) || mastering_title_match?(surface.track, title) }
        end
        matching.map do |slot|
          ReleaseTracklist.candidate(slot.recording, tracklist.evidence)
        end
      rescue ArgumentError
        []
      end
    end
    def self.mastering_title_match?(observed, title)
      interpretation = TitleInterpretation.call(observed)
      TitleInterpretation.mastering_only?(interpretation) && DiscoveryTitle.match?(interpretation["base_title"], title)
    end
    private_class_method :release_candidates, :mastering_title_match?

    def self.catalog_identity(surface)
      artist = stored_artist(surface.artist)
      return {} unless artist

      artist_mbid = artist.mbid || provider_ids("artist", [ artist.id ])[artist.id]
      return {} unless Clients::Musicbrainz::MBID.match?(artist_mbid.to_s)

      releases = Release.where(id: artist.release_artists.select(:release_id), catalog_verified_at: ..Time.current)
        .where.not(ingested_from_release_mbid: nil)
      names = CanonicalCatalog::Names.revisions(Release).where("lower(evidence->>'name') = ?", surface.album.to_s.downcase).select(:entity_id)
      editions = releases.where(title: surface.album).or(releases.where(id: names)).limit(2).to_a
      identity = { artist_mbid: }
      track = surface.track.to_s.downcase
      named = CanonicalCatalog::Names.revisions(Recording).where("lower(evidence->>'name') = ?", track).select(:entity_id)
      recordings = artist.recordings.where("lower(recordings.title) = ?", track)
        .or(artist.recordings.where(id: named)).limit(2).to_a
      if recordings.one?
        recording = recordings.first
        associated = provider_ids("recording", [ recording.id ])[recording.id] unless recording.mbid
        identity[:recording_mbid] = associated if associated
        alternate = !DiscoveryTitle.match?(surface.track, recording.title)
        if Clients::Musicbrainz::MBID.match?(recording.mbid.to_s) &&
            (CatalogRevision.exists?(entity_type: "Recording", entity_id: recording.id) ||
              (alternate && recording.verified_release_membership?))
          identity[:recording_mbid] = recording.mbid
        end
        identity[:recording_alias] = surface.track if identity[:recording_mbid] && alternate
      end
      if editions.one? && Clients::Musicbrainz::MBID.match?(editions.first.ingested_from_release_mbid.to_s)
        identity[:edition_mbid] = editions.first.ingested_from_release_mbid
        identity[:release_group_mbid] = editions.first.release_group_mbid if editions.first.release_group_mbid.present?
      end
      identity
    end

    def self.provider_ids(kind, ids)
      return {} if ids.empty?

      key = "#{kind}_id"
      CatalogExternalIdentity.where(provider: "musicbrainz", entity_kind: kind, key => ids)
        .pluck(key, :external_id).group_by(&:first).filter_map do |id, links|
          [ id, links.first.last ] if links.one?
        end.to_h
    end
    private_class_method :provider_ids

    def self.stored_artist(name)
      artists = Artist.where("lower(name) = ?", name.to_s.downcase).limit(2).to_a
      return artists.first if artists.one?
      return if artists.any? || name.blank?

      named = CanonicalCatalog::Names.revisions(Artist).where("lower(evidence->>'name') = ?", name.to_s.downcase).select(:entity_id)
      related = Artist.where(id: named).limit(2).to_a
      return related.first if related.one?
      return if related.any?

      # Only aliases retained from verified provider credits are eligible for reuse.
      rows = CatalogRevision.where(entity_type: "Recording")
        .where("evidence @> ?", { artist_credit: [ { credited_name: name } ] }.to_json)
        .joins("CROSS JOIN LATERAL jsonb_array_elements(catalog_revisions.evidence->'artist_credit') AS credit")
        .where("credit->>'credited_name' = ?", name)
        .distinct.limit(2).pluck(Arel.sql("credit->>'artist_mbid'"))
      Artist.find_by(mbid: rows.first) if rows.one?
    end
    private_class_method :stored_artist

    def self.canonical_artist_mbid(name)
      artist = stored_artist(name)
      artist && (artist.mbid || provider_ids("artist", [ artist.id ])[artist.id])
    end

    def self.checked_edition(surface, candidates)
      contexts = candidates.pluck("local_release_context").compact.uniq
      return {} unless contexts.one? && (release = Release.find_by(id: contexts.first.fetch("release_id")))
      return {} unless release.title == surface.album

      tracklist = ReleaseTracklist.new(release)
      tracklist.evidence == contexts.first ? tracklist.assessment_fields : {}
    rescue ArgumentError
      {}
    end
  end
end
