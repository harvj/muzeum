module RecordingResolution
  class Ledger
    VERSION = "exact-surface-v1"
    PAYLOAD_FIELDS = %w[artist_name album_name track_name].freeze
    EXACT_KEY_SQL = "resolution_surface_key(scrobbles.payload->>'artist_name', scrobbles.payload->>'album_name', scrobbles.payload->>'track_name')".freeze

    def self.attach!(scrobble)
      artist, album, track = scrobble.payload.values_at(*PAYLOAD_FIELDS)
      key = Surface.connection.select_value(
        Surface.sanitize_sql_array([ "SELECT resolution_surface_key(?, ?, ?)", artist, album, track ])
      )
      surface = Surface.find_by(lastfm_account_id: scrobble.lastfm_account_id, exact_key: key) ||
        Surface.create_or_find_by!(lastfm_account_id: scrobble.lastfm_account_id, artist:, album:, track:)
      unless [ surface.artist, surface.album, surface.track ] == [ artist, album, track ]
        raise ArgumentError, "Exact surface digest collision"
      end

      Membership.find_by(scrobble_id: scrobble.id) ||
        Membership.create_or_find_by!(scrobble_id: scrobble.id, surface_id: surface.id)
      surface
    end

    # The caller supplies the authenticated listener. Scope and author come from that identity.
    def self.record!(listener:, scrobble:, scope:, mode:, reason:, recording: nil, assessment: nil, metadata: {}, expected_head: nil, song: nil)
      raise ArgumentError, "Invalid listener decision scope" unless %i[surface scrobble].include?(scope)
      raise ArgumentError, "A reason is required" if reason.blank?
      raise ArgumentError, "Song-only attribution requires a Song and no recording" if mode == "song_only" && (!song || recording)
      raise ArgumentError, "Unexpected Song attribution" if song && mode != "song_only"

      # v0.9.3 reads this as an explicit unresolved decision and does not fall
      # through to an inherited mix. The new column refines that same head.
      stored_mode = mode == "song_only" ? "unresolved" : mode

      Decision.transaction do
        user = User.lock.find(listener.id)
        raise ActiveRecord::RecordNotFound unless user.login_enabled?

        user.user_lastfm_accounts.active.lock.find_by!(lastfm_account_id: scrobble.lastfm_account_id)
        surface = attach!(scrobble)
        surface.lock!
        stream = Decision.where(surface_id: surface.id, user_id: user.id,
          scrobble_id: scope == :scrobble ? scrobble.id : nil)
        head = stream.order(id: :desc).first
        raise ActiveRecord::StaleObjectError.new(head || surface, "append decision") unless head&.id == expected_head

        stream.create!(mode: stored_mode, song_id: song&.id, reason:, recording_id: recording&.id, assessment_id: assessment&.id,
          predecessor_id: head&.id, actor: "listener", version: VERSION,
          evidence: metadata.merge("observation_id" => scrobble.id))
      end
    end

    def self.assessments(listener)
      Assessment.where(group_id: Group.where(surface_id: visible_surfaces(listener)).select(:id))
    end

    def self.history(listener)
      Decision.where(surface_id: visible_surfaces(listener), user_id: [ nil, listener.id ])
    end

    def self.visible_surfaces(listener)
      grants = UserLastfmAccount.active.where(user_id: listener.id).joins(:user)
        .where(users: { disabled_at: nil, oidc_issuer: OidcClient::ISSUER })
        .where.not(users: { oidc_subject: [ nil, "" ] })
      Surface.where(lastfm_account_id: grants.select(:lastfm_account_id)).select(:id)
    end
    private_class_method :visible_surfaces

    # Start from recordings mentioned by a decision. The usual projection still chooses
    # the effective head, including later changes and individual exceptions.
    def self.for_recordings(listener, recording_ids)
      ids = Array(recording_ids).compact.uniq
      return effective(listener).none if ids.empty?

      ids = EffectiveRecordingMembership.ids_for(ids).uniq
      source_ids = EffectiveRecordingMembership.source_ids_for(ids)
      for_attributions(listener, Decision.where(recording_id: source_ids), native_recordings: source_ids)
        .where("effective_resolution.recording_id IN (?)", ids)
    end

    def self.for_song(listener, song)
      ids = EffectiveRecordingMembership.ids_for(song.recordings.ids).uniq
      source_ids = EffectiveRecordingMembership.source_ids_for(ids)
      decisions = Decision.where(song_id: song.id).or(Decision.where(recording_id: source_ids))
      for_attributions(listener, decisions, native_recordings: source_ids).where(
        "effective_resolution.song_id = :song OR (effective_resolution.song_id IS NULL AND effective_resolution.recording_id IN (:recordings))",
        song: song.id, recordings: ids)
    end

    def self.for_named_catalog(listener, recording_ids:, song_ids:)
      ids = EffectiveRecordingMembership.ids_for(recording_ids).uniq
      linked = SongRecordingDecision.heads.where(song_id: song_ids).pluck(:recording_id)
      song_recordings = EffectiveRecordingMembership.ids_for(linked).uniq
      source_ids = EffectiveRecordingMembership.source_ids_for(ids | song_recordings)
      decisions = Decision.where(recording_id: source_ids).or(Decision.where(song_id: song_ids))
      for_attributions(listener, decisions, native_recordings: source_ids).where(<<~SQL, recordings: ids, songs: song_ids, song_recordings:)
        effective_resolution.recording_id IN (:recordings) OR effective_resolution.song_id IN (:songs)
          OR (effective_resolution.song_id IS NULL AND effective_resolution.recording_id IN (:song_recordings))
      SQL
    end

    def self.for_attributions(listener, decisions, native_recordings: [])
      return Scrobble.none unless listener.id

      native = Scrobble.native_for(listener).where(recording_id: native_recordings).select("scrobbles.id")
      matching = Scrobble.sanitize_sql_array([ <<~SQL, { listener: listener.id } ])
        WITH relevant_decisions AS MATERIALIZED (
          SELECT DISTINCT surface_id, scrobble_id FROM (#{decisions.select(:surface_id, :scrobble_id, :user_id).to_sql}) decisions
          WHERE user_id = :listener OR (user_id IS NULL AND scrobble_id IS NULL)
        )
        SELECT scrobble_id FROM relevant_decisions WHERE scrobble_id IS NOT NULL
        UNION
        SELECT scrobbles.id FROM relevant_decisions
        JOIN resolution_surfaces surface ON surface.id = relevant_decisions.surface_id
        JOIN scrobbles ON scrobbles.lastfm_account_id = surface.lastfm_account_id
          AND #{EXACT_KEY_SQL} = surface.exact_key
          AND (surface.artist, surface.album, surface.track) IS NOT DISTINCT FROM
            (scrobbles.payload->>'artist_name', scrobbles.payload->>'album_name', scrobbles.payload->>'track_name')
        WHERE relevant_decisions.scrobble_id IS NULL
        UNION
        #{native.to_sql}
      SQL
      effective(listener).joins("JOIN (#{matching}) relevant_plays ON relevant_plays.scrobble_id = scrobbles.id")
    end
    private_class_method :for_attributions

    # Keep archive authorization in the query so a previously constructed relation observes revocation.
    def self.effective(listener)
      return Scrobble.none unless listener.id

      join = Scrobble.sanitize_sql_array([ <<~SQL, { listener: listener.id, issuer: OidcClient::ISSUER } ])
        LEFT JOIN user_lastfm_accounts resolution_grant
          ON resolution_grant.lastfm_account_id = scrobbles.lastfm_account_id
          AND resolution_grant.user_id = :listener AND resolution_grant.revoked_at IS NULL
        JOIN users resolution_listener ON resolution_listener.id = :listener
          AND (resolution_grant.user_id IS NOT NULL OR
            (scrobbles.listening_capture_id IS NOT NULL AND scrobbles.user_id = :listener))
          AND resolution_listener.disabled_at IS NULL AND resolution_listener.oidc_issuer = :issuer
          AND resolution_listener.oidc_subject IS NOT NULL AND resolution_listener.oidc_subject <> ''
        LEFT JOIN resolution_surfaces exact_surface ON exact_surface.lastfm_account_id = scrobbles.lastfm_account_id
          AND exact_surface.exact_key = #{EXACT_KEY_SQL}
          AND (exact_surface.artist, exact_surface.album, exact_surface.track) IS NOT DISTINCT FROM
            (scrobbles.payload->>'artist_name', scrobbles.payload->>'album_name', scrobbles.payload->>'track_name')
        #{effective_decision_join(":listener", "scrobbles.id", native: true)}
      SQL
      Scrobble.visible_to(listener).joins(join).select("scrobbles.*, effective_resolution.recording_id AS effective_recording_id, " \
        "effective_resolution.id AS effective_recording_decision_id, effective_resolution.mode AS effective_recording_mode, " \
        "effective_resolution.song_id AS explicit_song_id")
    end

    # Probe only surfaces that have ever had an assignment when building the
    # unresolved queue. The indexed lookup still evaluates every current head.
    def self.assigned_observation_ids(listener, accounts)
      assigned_observations(listener, accounts).select("assigned_plays.id")
    end

    def self.assigned_observations(listener, accounts)
      statement = Scrobble.sanitize_sql_array([ <<~SQL, { listener: Integer(listener.id) } ])
        (
        SELECT play.id, effective_resolution.id AS decision_id,
               effective_resolution.recording_id, effective_resolution.song_id
        FROM resolution_surfaces exact_surface
        CROSS JOIN LATERAL (
          SELECT scrobbles.id FROM scrobbles
          WHERE scrobbles.lastfm_account_id = exact_surface.lastfm_account_id AND #{EXACT_KEY_SQL} = exact_surface.exact_key
            AND (scrobbles.payload->>'artist_name', scrobbles.payload->>'album_name', scrobbles.payload->>'track_name')
              IS NOT DISTINCT FROM (exact_surface.artist, exact_surface.album, exact_surface.track)
          OFFSET 0
        ) play
        #{effective_decision_join(":listener", "play.id")}
        WHERE exact_surface.lastfm_account_id IN (#{accounts.to_sql})
          AND EXISTS (
            SELECT FROM resolution_decisions d WHERE d.surface_id = exact_surface.id
              AND (d.user_id = :listener OR d.user_id IS NULL) AND (d.recording_id IS NOT NULL OR d.song_id IS NOT NULL)
          )
          AND (effective_resolution.recording_id IS NOT NULL OR effective_resolution.song_id IS NOT NULL)
        ) assigned_plays
      SQL
      Scrobble.from(statement)
    end

    def self.effective_decision_join(user, observation, native: false)
      projection = if EffectiveRecordingMembership.active?
        "SELECT head.id, head.mode, COALESCE(membership.survivor_id, head.recording_id) AS recording_id, head.song_id " \
          "FROM (%s) head LEFT JOIN effective_recording_memberships membership ON membership.recording_id = head.recording_id"
      else
        "%s"
      end
      head = <<~SQL
          SELECT id, mode, recording_id, song_id FROM (
            (SELECT id, mode, recording_id, song_id, 1 AS priority FROM resolution_decisions
             WHERE surface_id = exact_surface.id AND user_id = #{user} AND scrobble_id = #{observation}
             ORDER BY id DESC LIMIT 1)
            UNION ALL
            (SELECT id, mode, recording_id, song_id, 2 AS priority FROM resolution_decisions
             WHERE surface_id = exact_surface.id AND user_id = #{user} AND scrobble_id IS NULL
             ORDER BY id DESC LIMIT 1)
            UNION ALL
            (SELECT id, mode, recording_id, song_id, 3 AS priority FROM resolution_decisions
             WHERE surface_id = exact_surface.id AND user_id IS NULL AND scrobble_id IS NULL
             ORDER BY id DESC LIMIT 1)
            #{if native
                "UNION ALL (SELECT NULL::bigint, 'resolved', scrobbles.recording_id, NULL::bigint, 0 " \
                  "WHERE scrobbles.listening_capture_id IS NOT NULL)"
              end}
          ) heads WHERE (priority = 0 OR exact_surface.id IS NOT NULL) AND mode <> 'inherit' ORDER BY priority LIMIT 1
      SQL
      "LEFT JOIN LATERAL (#{format(projection, head)}) effective_resolution ON true"
    end
    private_class_method :effective_decision_join
  end
end
