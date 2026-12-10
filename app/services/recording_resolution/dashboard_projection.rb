module RecordingResolution
  class DashboardProjection
    def initialize(listener)
      @listener = listener
      @workspace = Workspace.new(listener)
      @imported = @workspace.observations
      active_accounts = listener.user_lastfm_accounts.active.select(:lastfm_account_id)
      exclusions = PlayExclusion.where(user: listener).where("play_exclusions.scrobble_id = assigned_plays.id").select(:id)
      @resolved_imports = Ledger.assigned_observations(listener, active_accounts).where.not(exclusions.arel.exists)
    end

    def build
      coverage, candidates, imports = measured(:surfaces) { surface_summary }
      knowledge, character = measured(:canonical) { canonical_summary(imports) }
      {
        "captured_at" => Time.current.utc.iso8601(6),
        "surfaces" => coverage,
        "knowledge" => knowledge,
        "character" => character,
        "recommendations" => measured(:ranking) { DashboardRecommendations.new(candidates).rank }
      }
    end

    private

    def measured(phase, &work)
      ActiveSupport::Notifications.instrument("project.resolution_dashboard", phase:, &work)
    end

    def surface_summary
      rows = ApplicationRecord.connection.select_all(<<~SQL).to_a
        WITH effective_imports AS MATERIALIZED (
          #{@resolved_imports.reselect("assigned_plays.id", "assigned_plays.decision_id", "assigned_plays.recording_id", "assigned_plays.song_id").to_sql}
        ), observations_by_surface AS (
          SELECT scrobbles.lastfm_account_id AS account_id,
                 scrobbles.payload->>'artist_name' AS artist,
                 scrobbles.payload->>'album_name' AS album,
                 scrobbles.payload->>'track_name' AS track,
                 COUNT(*) AS play_count, 0 AS resolved,
                 MAX(scrobbles.id) AS observation_id, MAX(scrobbles.played_at) AS latest_play,
                 NULL::timestamp AS latest_decision
          FROM (#{@imported.to_sql}) scrobbles
          GROUP BY 1, 2, 3, 4
          UNION ALL
          SELECT scrobbles.lastfm_account_id, scrobbles.payload->>'artist_name',
                 scrobbles.payload->>'album_name', scrobbles.payload->>'track_name',
                 0, COUNT(*), NULL, NULL, MAX(decision.created_at)
          FROM effective_imports
          JOIN scrobbles ON scrobbles.id = effective_imports.id
          LEFT JOIN resolution_decisions decision ON decision.id = effective_imports.decision_id
          GROUP BY 1, 2, 3, 4
        ), groups AS MATERIALIZED (
          SELECT account_id, artist, album, track,
                 SUM(resolved)::bigint AS resolved, SUM(play_count - resolved)::bigint AS pending,
                 MAX(observation_id) AS observation_id, MAX(latest_play) AS latest_play,
                 MAX(latest_decision) AS latest_decision
          FROM observations_by_surface
          GROUP BY 1, 2, 3, 4
        ), summary AS (
          SELECT COUNT(*) AS total, COUNT(*) FILTER (WHERE resolved > 0) AS resolved FROM groups
        ), related AS (
          SELECT account_id, artist, album,
                 COUNT(*) FILTER (WHERE resolved > 0) AS related_resolved,
                 COUNT(*) FILTER (WHERE resolved = 0) AS related_pending,
                 MAX(latest_decision) AS related_decision
          FROM groups
          WHERE NULLIF(BTRIM(artist), '') IS NOT NULL AND NULLIF(BTRIM(album), '') IS NOT NULL
          GROUP BY 1, 2, 3
        ), popular AS (
          SELECT * FROM groups WHERE resolved = 0 ORDER BY pending DESC, latest_play DESC, observation_id DESC LIMIT 120
        ), recent AS (
          SELECT * FROM groups WHERE resolved = 0 ORDER BY latest_play DESC, observation_id DESC LIMIT 40
        ), candidates AS (
          SELECT * FROM popular UNION SELECT * FROM recent
        )
        SELECT summary.*,
               CASE WHEN ROW_NUMBER() OVER () = 1 THEN (
                 SELECT COALESCE(jsonb_agg(DISTINCT jsonb_build_array(recording_id, song_id)), '[]'::jsonb)::text
                 FROM effective_imports
               ) END AS import_identities,
               candidates.observation_id, candidates.artist, candidates.album, candidates.track,
               candidates.pending, candidates.latest_play, related.related_resolved, related.related_pending, related.related_decision,
               investigation.state AS investigation_state, investigation.updated_at AS investigated_at,
               assessment.created_at AS assessment_at, assessment.has_candidate
        FROM summary
        LEFT JOIN candidates ON true
        LEFT JOIN related USING (account_id, artist, album)
        LEFT JOIN scrobbles source ON source.id = candidates.observation_id
        LEFT JOIN resolution_surfaces surface ON surface.lastfm_account_id = candidates.account_id
          AND surface.exact_key = resolution_surface_key(candidates.artist, candidates.album, candidates.track)
          AND (surface.artist, surface.album, surface.track) IS NOT DISTINCT FROM (candidates.artist, candidates.album, candidates.track)
        CROSS JOIN LATERAL (
          SELECT COALESCE(jsonb_object_agg(key, value), '{}'::jsonb) AS claims
          FROM jsonb_each(source.payload::jsonb)
          WHERE key IN ('artist_mbid', 'album_mbid', 'track_mbid')
        ) observed
        LEFT JOIN LATERAL (
          SELECT import.state, import.updated_at FROM catalog_imports import
          WHERE (import.kind = 'recording_investigation' AND import.entity_id IN (
            SELECT evidence_group.id FROM resolution_groups evidence_group
            WHERE evidence_group.surface_id = surface.id AND evidence_group.claims = observed.claims
          )) OR (import.kind = 'assessment' AND import.entity_id = surface.id)
          ORDER BY (import.kind = 'recording_investigation') DESC, import.id DESC LIMIT 1
        ) investigation ON true
        LEFT JOIN LATERAL (
          SELECT retained.created_at,
                 (CASE WHEN jsonb_typeof(retained.evidence->'ranking') = 'array' THEN jsonb_array_length(retained.evidence->'ranking') > 0 ELSE false END
                  OR COALESCE(jsonb_typeof(retained.evidence->'verified_recording') = 'object', false)
                  OR CASE WHEN jsonb_typeof(retained.evidence->'candidates') = 'array' THEN jsonb_array_length(retained.evidence->'candidates') > 0 ELSE false END) AS has_candidate
          FROM resolution_groups evidence_group
          JOIN resolution_assessments retained ON retained.group_id = evidence_group.id
          WHERE evidence_group.surface_id = surface.id AND evidence_group.claims = observed.claims
          ORDER BY retained.id DESC LIMIT 1
        ) assessment ON true
      SQL
      imports = JSON.parse(rows.first.fetch("import_identities"))
      [ rows.first.slice("total", "resolved"), rows.select { |row| row["observation_id"] }, imports ]
    end

    def canonical_summary(imports)
      native = Ledger.effective(@listener).where(scrobbles: { id: Scrobble.native_for(@listener).select(:id) })
        .reselect("effective_resolution.recording_id").distinct.pluck(Arel.sql("effective_resolution.recording_id"))
      counts = imports | native.map { |recording| [ recording, nil ] }
      recording_ids = counts.filter_map(&:first).uniq
      explicit_song_ids = counts.filter_map { |_, song| song }.uniq
      unspecified_ids = counts.filter_map { |recording, song| recording unless song }.uniq
      sources = EffectiveRecordingMembership.source_ids_for(recording_ids)
      song_sources = EffectiveRecordingMembership.source_ids_for(unspecified_ids)
      song_ids = explicit_song_ids | SongRecordingDecision.heads.where(recording_id: song_sources).where.not(song_id: nil).distinct.pluck(:song_id)
      possible_releases = CatalogTrackSlot.where(recording_id: sources).distinct.pluck(:release_id)
      recordings = recording_ids.to_set
      releases = ReleaseConfigurationSelection.new(@listener, possible_releases).memberships
        .filter_map { |release_id, recording_id| release_id if recordings.include?(recording_id) }.uniq
      counts = {
        "Artists" => RecordingArtist.where(recording_id: recording_ids).distinct.count(:artist_id),
        "Songs" => song_ids.size, "Recordings" => recording_ids.size, "Releases" => releases.size
      }
      [ counts, character(recording_ids) ]
    end

    def character(recording_ids)
      units = MusicalIdentity::Palette::COLORS.keys.index_with(0).merge("neutral" => 0)
      Recording.where(id: recording_ids).find_in_batches do |recordings|
        direct, inherited = MusicalIdentityDecision.presentation_for(recordings, listener: @listener)
        recordings.each do |recording|
          key = [ "Recording", recording.id ]
          colors = direct[key]&.effective_colors.presence || inherited.dig(key, :colors) || [ "neutral" ]
          colors.each { |color| units[color] += 2 / colors.size }
        end
      end
      units
    end
  end
end
