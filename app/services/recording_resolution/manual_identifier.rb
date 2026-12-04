module RecordingResolution
  class ManualIdentifier
    def self.parse(input)
      value = input.to_s.strip
      return if value.bytesize > 400
      return value.downcase if Clients::Musicbrainz::MBID.match?(value)

      uri = URI.parse(value)
      return unless uri.is_a?(URI::HTTPS) && %w[musicbrainz.org www.musicbrainz.org].include?(uri.host) &&
        uri.userinfo.nil? && uri.port == 443

      id = uri.path[%r{\A/recording/([^/]+)/?\z}, 1]
      id.downcase if Clients::Musicbrainz::MBID.match?(id.to_s)
    rescue URI::InvalidURIError
      nil
    end

    def self.feedback(surface, assessment, recording_mbid, edition:, confirms_album:)
      evidence = assessment.evidence
      lookup = evidence.fetch("manual_identifier")
      candidate = Workspace.candidates(assessment).find { |row| row["id"] == recording_mbid }
      credits = Array(candidate.fetch("artist-credit"))
      artist = credits.first["artist"] if credits.one?
      observed = { "artist" => surface.artist, "recording" => surface.track, "publication" => surface.album }
      canonical = { "artist" => artist&.fetch("name", nil), "recording" => candidate["title"], "publication" => edition&.fetch("title", nil) }
      provider_alias = Array(lookup["artist_aliases"]).any? do |alias_row|
        name = alias_row.is_a?(Hash) ? alias_row["name"] : alias_row
        DiscoveryTitle.match?(observed["artist"], name)
      end
      related_artist = artist && (provider_alias || DiscoveryTitle.match?(observed["artist"], artist["name"]))
      reasons = Array(lookup["prior_findings"])
      reasons |= [ "alternate_artist_name" ] if provider_alias && !DiscoveryTitle.match?(observed["artist"], artist&.fetch("name", nil))
      different_script = observed.any? do |kind, caption|
        [ caption, canonical[kind] ].any? { |text| text.to_s.match?(/[\p{Han}\p{Hiragana}\p{Katakana}]/) } &&
          [ caption, canonical[kind] ].any? { |text| text.to_s.match?(/\p{Latin}/) } &&
          !DiscoveryTitle.match?(caption, canonical[kind]) && caption.present? && canonical[kind].present?
      end
      reasons |= [ "different_script" ] if different_script

      {
        "method" => "listener_supplied_recording_mbid", "observed" => observed, "canonical" => canonical,
        "requested_mbid" => lookup.fetch("requested_mbid"), "recording_mbid" => recording_mbid,
        "artist_mbid" => artist&.fetch("id", nil), "artist_evidence" => related_artist ? "provider_verified" : "provisional",
        "edition_mbid" => edition&.fetch("id", nil), "publication_evidence" => confirms_album && edition ? "listener_confirmed" : "provisional",
        "preceding_assessment_id" => lookup["preceding_assessment_id"], "discovery_findings" => reasons.presence || [ "unknown" ]
      }.compact
    end

    def self.prior_findings(evidence, mbid)
      codes = Array(evidence["reasons"])
      findings = []
      findings << "provider_unavailable" if codes.include?("provider_temporarily_unavailable") || evidence["recording_search_failures"].present?
      findings << "incomplete_publication_discovery" if evidence["release_lookup_errors"].present? || evidence["pending_album_editions"].present?
      if Workspace.candidate_evidence(evidence).any? { |candidate| candidate["id"] == mbid } &&
          evidence["ranking"].is_a?(Array) && evidence["ranking"].none? { |rank| rank["recording_mbid"] == mbid }
        findings << "candidate_rejected"
      end
      findings
    end

    # Personal confirmation contributes discovery hints only. Scope them to the
    # listener and archive, and ignore superseded decisions and competing artists.
    def self.hints(surface, listener:, claims:)
      observed_artists = Surface.where(lastfm_account_id: surface.lastfm_account_id, artist: surface.artist).select(:id)
      rows = Decision.where(surface_id: observed_artists, user_id: listener.id, scrobble_id: nil, mode: "resolved")
        .where("evidence ? 'manual_identifier'")
        .where("NOT EXISTS (SELECT 1 FROM resolution_decisions successor WHERE successor.predecessor_id = resolution_decisions.id)")
        .order(id: :desc).limit(25).pluck(:evidence).filter_map { |entry| entry["manual_identifier"] }
        .select { |entry| entry["artist_evidence"] == "provider_verified" }
      ids = rows.pluck("artist_mbid").compact.uniq
      return {} unless ids.one?
      return {} if claims["artist_mbid"].present? && claims["artist_mbid"] != ids.first

      known = LocalCandidates.canonical_artist_mbid(surface.artist)
      return {} if known && known != ids.first

      hints = { artist_mbid: ids.first }
      tracks = rows.select { |row| row.dig("observed", "recording") == surface.track && row.dig("observed", "publication") == surface.album }
      recordings = tracks.pluck("recording_mbid").compact.uniq
      hints[:manual_recording_mbid] = recordings.first if recordings.one? && claims["track_mbid"].blank?
      if surface.album.present?
        editions = rows.select { |row| row["publication_evidence"] == "listener_confirmed" && row.dig("observed", "publication") == surface.album }
          .pluck("edition_mbid").compact.uniq
        hints[:edition_mbid] = editions.first if editions.one? && claims["album_mbid"].blank?
      end
      hints
    end
  end
end
