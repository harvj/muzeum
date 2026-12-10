module CanonicalCatalog
  class Processor
    MAX_ATTEMPTS = 5
    MAX_EDITIONS = 25

    def initialize(request, session_factory: nil)
      @request = request
      @session_factory = session_factory || ->(row, token) { RecordingResolution::ProviderSession.new(row, token, catalog: true) }
      @musicbrainz = Clients::Musicbrainz.new
    end

    def call
      @token = claim
      return unless @token

      yield if block_given?

      @session = @session_factory.call(@request, @token)
      @store = Store.new(@request, @session)
      case @request.kind
      when "recording", CatalogImport::RECORDING_METADATA then import_recording
      when "release" then import_release
      when ReleaseHistory::KIND then investigate_release_history
      when MusicalIdentity::AutomaticAssignment::KIND then interpret_artist_genres
      when MusicalIdentity::AutomaticAssignment::ACQUISITION_KIND then acquire_artist_genres
      when "artist" then import_artist
      when "artist_geography" then import_artist_geography
      when NativeListening::SideLayout::KIND then investigate_side_layouts
      when "assessment", "recording_investigation" then assess
      end
    rescue RecordingResolution::ProviderError => error
      retry_or_fail(error)
    rescue Store::Unverified, KeyError, TypeError => error
      complete("incomplete", error.is_a?(Store::Unverified) ? error.message : "Provider evidence is incomplete")
    rescue ActiveRecord::Deadlocked, ActiveRecord::LockWaitTimeout
      retry_or_fail(RecordingResolution::ProviderError.new("Catalog write was interrupted; retry pending"))
    rescue ActiveRecord::StaleObjectError
      nil
    end

    private

    def claim
      @request.with_lock do
        return unless (@request.state == "pending" && @request.due_at <= Time.current) ||
          (@request.state == "refreshing" && @request.lease_until <= Time.current)

        SecureRandom.uuid.tap do |token|
          @request.update!(state: "refreshing", lease_token: token, lease_until: RecordingResolution::ProviderSession::LEASE.from_now)
        end
      end
    end

    def locked
      @request.with_lock do
        RecordingResolution::ProviderSession.assert_lease!(@request, @token, state: "refreshing")
        yield
      end
    end

    def complete(state = "imported", failure = nil)
      locked do
        yield if block_given?
        @request.update!(state:, failure:, lease_token: nil, lease_until: nil)
      end
    end

    def retry_or_fail(error)
      locked do
        attempts = @request.attempts + (error.deferred ? 0 : 1)
        stopped = error.terminal || attempts >= MAX_ATTEMPTS || (%w[recording_investigation artist_geography release_history].include?(@request.kind) && @request.created_at <= 1.day.ago)
        if @surface && (!error.deferred || @evaluator&.evidence&.key?("recording_search_failures"))
          persist_assessment_failure(error, stopped)
        end
        search_failures = @evaluator&.evidence&.fetch("recording_search_failures", nil)
        @request.context = @request.context.merge("recording_search_failures" => search_failures) if search_failures.present?
        @request.update!(state: stopped ? "failed" : "pending", attempts:, failure: error.message,
          due_at: retry_due_at(error, attempts), lease_token: nil, lease_until: nil)
      end
    end

    def retry_due_at(error, attempts)
      return error.retry_at + rand.seconds if error.deferred
      return [ error.retry_at, (2**attempts).seconds.from_now ].compact.max + (rand * 3).seconds if error.http_status.in?([ 429, 503 ])

      [ error.retry_at, (2**attempts).seconds.from_now ].compact.max
    end

    def interpret_artist_genres
      artist = Artist.find(@request.entity_id)
      policy = MusicalIdentity::AutomaticAssignment
      return complete if policy.deliberate?(artist)

      mbid = policy.mbids([ artist ])[artist]
      return complete("incomplete", "No unambiguous MusicBrainz Artist association") unless mbid

      retained = policy.retained(artist, mbid) unless @request.context["refresh"]
      return complete("incomplete", "No retained MusicBrainz Artist genres or tags") if !retained && @request.context["retained_only"]

      if retained
        source = retained.evidence.fetch("musicbrainz").slice("id", "genres", "tags")
        provenance = { "source_revision_id" => retained.evidence["source_revision_id"] || retained.id }
      else
        source = policy.metadata(@musicbrainz.catalog_artist(@session, mbid), mbid)
        raise Store::Unverified, "MusicBrainz Artist genre evidence is incomplete" unless source

        provenance = { "requests" => @session.provenance }
      end
      complete { policy.record!(artist, @request, source, provenance:) }
    end

    def acquire_artist_genres
      policy = MusicalIdentity::AutomaticAssignment
      artist = Artist.find(@request.entity_id)
      mbid = @request.context.fetch("mbid")
      return complete("incomplete", "MusicBrainz Artist association changed") unless policy.mbids([ artist ])[artist] == mbid

      response = @musicbrainz.catalog_artist(@session, mbid, with_status: true)
      if response["status"] == 404
        evidence = { "missing_mbid" => mbid }
      else
        source = policy.metadata(response["data"], mbid)
        raise Store::Unverified, "MusicBrainz Artist genre evidence is incomplete" unless source

        evidence = { "musicbrainz" => source }
      end
      complete do
        CatalogRevision.create!(entity_type: policy::EVIDENCE_TYPE, entity_id: artist.id, catalog_import: @request,
          evidence: evidence.merge("requests" => @session.provenance))
      end
    end

    def import_artist
      artist = Artist.find(@request.entity_id)
      data = @musicbrainz.catalog_artist(@session, artist.mbid)
      raise Store::Unverified, "Artist identity could not be verified" unless data && data["id"] == artist.mbid

      geography = nil
      complete do
        @store.artist(data)
        Names.retain_provider_aliases!(artist, data["aliases"], source_url: "https://musicbrainz.org/artist/#{artist.mbid}")
        ids = Array(data["wikidata_ids"])
        if ids.any?
          geography = CatalogImport.request!("artist_geography", artist.id,
            data.slice("id", "country", "area", "begin-area", "wikidata_ids"))
        end
      end
      geography&.dispatch
    end

    def import_artist_geography
      artist = Artist.find(@request.entity_id)
      source = @request.context
      ids = Array(source["wikidata_ids"])
      raise Store::Unverified, "MusicBrainz artist identity changed" unless artist.mbid == source["id"]

      evidence = if ids.one?
        ArtistGeography.new(Clients::Wikimedia.new(@session)).call(mbid: artist.mbid, entity_id: ids.first, musicbrainz: source)
      else
        { "provider" => "wikidata", "status" => "conflicting_identifiers", "musicbrainz" => source }
      end
      complete do
        CatalogRevision.create!(entity_type: ArtistGeography::ENTITY_TYPE, entity_id: artist.id,
          catalog_import: @request, evidence: evidence.merge("requests" => @session.provenance))
      end
    end

    def investigate_side_layouts
      release = Release.where.not(catalog_verified_at: nil).find(@request.entity_id)
      group = release.release_group_mbid
      raise Store::Unverified, "No verified MusicBrainz release group" unless Clients::Musicbrainz::MBID.match?(group.to_s)

      retained = CatalogRevision.where(entity_type: NativeListening::SideLayout::TYPE, entity_id: release.id)
        .pluck(Arel.sql("evidence->>'edition_id'"))
      editions = @musicbrainz.collection_editions(@session, group, limit: 25, media: true)
      ids = editions.select { |edition| Array(edition["media"]).any? { |medium| medium["format"].to_s.match?(/vinyl/i) } }
        .pluck("id").uniq - retained
      layouts = ids.first(4).filter_map do |id|
        edition = @musicbrainz.edition(@session, id, catalog: true)
        NativeListening::SideLayout.derive(release, edition) if edition
      end
      complete do
        layouts.each do |layout|
          CatalogRevision.create!(entity_type: NativeListening::SideLayout::TYPE, entity_id: release.id,
            catalog_import: @request, evidence: layout.merge("requests" => @session.provenance))
        end
      end
    end

    def investigate_release_history
      tracklist = RecordingResolution::ReleaseTracklist.new(Release.find(@request.entity_id))
      raise Store::Unverified, "The verified release changed. Start a new investigation." unless tracklist.revision.id == @request.context["reference_revision_id"]

      evidence = ReleaseHistory.new(tracklist, @musicbrainz, @session).call
      limitations = evidence.fetch("limitations")
      complete(limitations.empty? ? "imported" : "incomplete", limitations.first) do
        CatalogRevision.create!(entity_type: ReleaseHistory::KIND, entity_id: @request.entity_id, catalog_import: @request, evidence:)
      end
    rescue ArgumentError
      complete("incomplete", "The release has no verified reference tracklist.")
    end

    def import_release
      release = Release.find(@request.entity_id)
      edition = fetch_edition(release.ingested_from_release_mbid)
      complete { @store.release(edition.data, edition.slots) }
    end

    def import_recording
      recording = Recording.find(@request.entity_id)
      mbid = recording.mbid
      data = @musicbrainz.verify_recording(@session, mbid, catalog: true)["data"]
      raise Store::Unverified, "Selected recording identity could not be verified" unless data && data["id"] == mbid

      assessment = RecordingResolution::Assessment.find_by(id: @request.context["assessment_id"])
      history = assessment&.evidence&.dig("recording_publications", mbid) || {}
      publication = if history.key?("verified_publications")
        history.fetch("verified_publications").find { |appearance| appearance["precedence"] == "earliest" }&.slice("id", "title", "date")
      else
        history["earliest_publication"]
      end
      locked { @store.recording(data, expected: mbid, publication:) }
      return complete if @request.kind == CatalogImport::RECORDING_METADATA || @request.context.key?("assessment_id")

      ids = Array(data["releases"]).filter_map do |appearance|
        group = appearance["release-group"]
        classified = appearance["status"].present? && group&.fetch("primary-type", nil).present? &&
          group["first-release-date"].present?
        next if classified && !automatic_collection?(appearance)

        id = appearance["id"]
        id if Clients::Musicbrainz::MBID.match?(id.to_s)
      end.uniq.sort
      if ids.size > MAX_EDITIONS
        return complete("incomplete", "Release memberships pending. More editions require verification than this import can check.")
      end

      pending = false
      editions = ids.filter_map do |id|
        edition = fetch_edition(id, recording_mbid: mbid)
        edition if automatic_collection?(edition.data)
      rescue Store::Unverified
        pending = true
        nil
      end
      contexts = editions.group_by { |edition| edition.data.dig("release-group", "id") }
      pending ||= contexts.empty?
      remaining_editions = MAX_EDITIONS - ids.size
      contexts.each do |group, matches|
        unless matches.any? { |edition| Edition.original_context?(edition.data) }
          original_date = matches.first.data.dig("release-group", "first-release-date")
          originals = @musicbrainz.collection_editions(@session, group, limit: MAX_EDITIONS).select do |row|
            row["date"] == original_date
          end
          if originals.size > remaining_editions
            raise Store::Unverified, "Original tracklists exceed the evidence budget"
          end
          remaining_editions -= originals.size
          matches += originals.map { |row| fetch_edition(row.fetch("id")) }.select do |edition|
            edition.data.dig("release-group", "id") == group && Edition.original_context?(edition.data)
          end
        end
        construction = Construction.new(matches)
        edition = construction.base
        pending ||= edition.slots.none? { |slot| slot.dig(:recording, "id") == mbid }
        locked do
          @store.release(edition.data, edition.slots, strict_collection: true,
            checked_editions: construction.appearances, chronology_assertions: construction.chronology_assertions)
        end
      rescue Store::Unverified
        pending = true
      end
      pending ? complete("incomplete", "Some release memberships remain pending verification.") : complete
    end

    # The legacy unattended import must not gain new admission authority when
    # explicit Resolution investigation learns about other kinds of releases.
    def automatic_collection?(data)
      group = data.fetch("release-group", {})
      Edition.collection_context?(data) && group["primary-type"].in?(%w[Album Single EP]) &&
        Array(group["secondary-types"]).empty?
    end

    def fetch_edition(id, recording_mbid: nil)
      id = Store.mbid!(id)
      Edition.new(@musicbrainz.edition(@session, id, catalog: true), id, recording_mbid:)
    end

    def assess
      if @request.kind == "recording_investigation" && @request.created_at <= 1.day.ago
        return complete("failed", "Investigation expired before completion.")
      end

      @group = RecordingResolution::Group.find(@request.entity_id) if @request.kind == "recording_investigation"
      surface = RecordingResolution::Surface.find(@group ? @group.surface_id : @request.entity_id)
      user = User.find_by(id: @request.context["requester_id"])
      unless user&.login_enabled? && user.user_lastfm_accounts.active.exists?(lastfm_account_id: surface.lastfm_account_id)
        return complete("incomplete", "Archive access ended before this evidence check.")
      end

      observation = Scrobble.where(lastfm_account_id: surface.lastfm_account_id).find(@request.context.fetch("observation_id"))
      @surface = surface
      @claims = observation.payload.slice(*RecordingResolution::PilotRunner::CLAIM_FIELDS)
      if @group && (@group.claims != @claims || !RecordingResolution::Workspace.new(user).surface(observation)&.id.eql?(surface.id))
        return complete("incomplete", "Observation claims no longer match this investigation.")
      end
      return assess_track_provenance if @request.context["provenance_mbid"]

      return assess_manual_identifier if @request.context["manual_mbid"].present?

      @local_candidates = RecordingResolution::LocalCandidates.call(surface)
      identity = RecordingResolution::ManualIdentifier.hints(surface, listener: user, claims: @claims)
        .merge(RecordingResolution::LocalCandidates.catalog_identity(surface))
      @canonical_publication = identity.slice(:edition_mbid, :release_group_mbid).stringify_keys
      shared_publication = RecordingResolution::RetainedPublication.for(surface, identity)

      if (reassessment = @group && RecordingResolution::Assessment.find_by(id: @request.context["reassessment_id"], group_id: @group.id))
        @previous_publication_evidence = reassessment.evidence
        review = RecordingResolution::ReleaseReview.new(reassessment.evidence)
        prior_ranks = RecordingResolution::Ranking.call(surface, reassessment.evidence, source_hints: true)
        version_conflict = surface.album.present? && RecordingResolution::Ranking.incompatible_versions_only?(prior_ranks)
        retry_album = version_conflict || qualified_album_unchecked?(surface, reassessment.evidence) ||
          (surface.album.present? && reassessment.evidence["discovery_version"] != RecordingResolution::Evaluator::DISCOVERY_VERSION &&
            Array(reassessment.evidence["construction_editions"]).none? { |edition| RecordingResolution::DiscoveryTitle.release_context?(surface.album, edition) })
        if !retry_album && retained_qualification?(reassessment) && pending_album_editions(reassessment.evidence).empty?
          evidence = RecordingResolution::RetainedPublication.merge(reassessment.evidence.dup, shared_publication)
          evidence["construction_editions"] = (Array(evidence["construction_editions"]) +
            RecordingResolution::ReviewRelease.retained_editions(evidence)).uniq { |data| data["id"] }
          evidence["reassessment"] = { "previous_id" => reassessment.id, "checked_at" => Time.current.utc.iso8601(6) }
          investigate_publication(surface, evidence)
          return complete_assessment(evidence)
        end
        if review.policy || (!retry_album && reusable_discovery?(reassessment) && pending_album_editions(reassessment.evidence).empty?)
          evidence = RecordingResolution::RetainedPublication.merge(reassessment.evidence.dup, shared_publication)
          evidence = RecordingResolution::ReleaseReview.new(evidence).refresh(@musicbrainz, @session) if review.policy
          evidence["reassessment"] = { "previous_id" => reassessment.id, "checked_at" => Time.current.utc.iso8601(6) }
          evidence["reused_publication_requests"] = (Array(evidence["reused_publication_requests"]) + Array(evidence["requests"])).uniq
          retry_pending_publications(evidence) unless review.policy
          return complete_assessment(evidence)
        end
      end

      unless @request.context["refresh"] == true || RecordingResolution::TitleInterpretation.call(surface.track)
        local_evidence = { "source_claims" => @claims, "candidates" => @local_candidates, "reasons" => [] }
        local_evidence["canonical_artist_mbid"] = identity[:artist_mbid] if identity[:artist_mbid]
        local_evidence.merge!(RecordingResolution::LocalCandidates.checked_edition(surface, @local_candidates))
        ranks = RecordingResolution::Ranking.call(surface, local_evidence, source_hints: true)
        return complete { write_assessment(local_evidence) } if ranks.one? && RecordingResolution::Ranking.recommended?(ranks)
      end
      previous = RecordingResolution::Assessment.where(group_id: @group&.id, created_at: 1.day.ago..).where("evidence ? 'construction_editions'")
        .order(id: :desc).pick(:evidence)
      retained = Array(previous&.fetch("construction_editions", nil))
      retained = (retained + Array(shared_publication["construction_editions"])).uniq { |edition| edition["id"] }
      retained |= RecordingResolution::ReviewRelease.retained_editions(reassessment.evidence) if reassessment
      interrupted = reassessment&.evidence || RecordingResolution::Assessment.where(group_id: @group&.id, created_at: 1.day.ago..)
        .order(id: :desc).pick(:evidence)
      failed_endpoint = interrupted&.dig("reason_details", "provider_temporarily_unavailable", "endpoint")
      release_interrupted = failed_endpoint.to_s.start_with?("/ws/2/release/") || interrupted&.fetch("release_lookup_errors", nil).present?
      retained_candidates = release_interrupted && @request.context["manual_mbid"].blank? ?
        Array(interrupted["candidates"]) : []
      if version_conflict && @request.context.values_at("manual_mbid", "release_mbid", "contribution_draft_id").none?(&:present?)
        retained_candidates = Array(reassessment.evidence["candidates"])
        retained |= Array(reassessment.evidence["construction_editions"])
      end
      contextual = retained_contextual_candidates(surface, identity[:artist_mbid] || @claims["artist_mbid"])
      contribution = @request.context["contribution_draft_id"].present?
      retained_candidates = Array(interrupted&.fetch("candidates", nil)) if contribution
      if contextual && !contribution
        retained_candidates, @retained_recording_lookup = contextual
      end
      @evaluator = RecordingResolution::Evaluator.new(@session, discogs: nil, workspace: true,
        review_alternative: @request.context["refresh"] == true, review_release: @request.context["release_mbid"],
        catalog_identity: identity, origins: false, adaptive: true, retained:, retained_candidates:, retry_editions: pending_album_editions(interrupted || {}), search_failures: Array(@request.context["recording_search_failures"]), contribution:)
      evidence = @evaluator.call(surface, @claims)
      credits = Array(evidence["candidates"]).flat_map { |candidate| Array(candidate["artist-credit"]) }.filter_map { |credit| credit["artist"] }
      aliases = credits.select { |artist| artist["aliases"].present? }.group_by { |artist| artist["id"] }
        .transform_values { |rows| rows.flat_map { |artist| artist["aliases"] }.uniq }
      evidence["credited_artist_aliases"] = aliases if aliases.any?
      if previous
        evidence["reused_publication_requests"] =
          (Array(previous["reused_publication_requests"]) + Array(previous["requests"])).uniq
      end
      evidence = RecordingResolution::RetainedPublication.merge(evidence, shared_publication)
      evidence["retained_recording_lookup"] = @retained_recording_lookup if @retained_recording_lookup
      evidence["discovery_version"] = RecordingResolution::Evaluator::DISCOVERY_VERSION
      investigate_publication(surface, evidence)
      edition_slots = Array(evidence["slots"])
      candidates = RecordingResolution::Workspace.candidate_evidence(evidence)
      supported = candidates.select do |candidate|
        candidate["title"] == surface.track &&
          Array(candidate["artist-credit"]).map { |credit| "#{credit["name"]}#{credit["joinphrase"]}" }.join == surface.artist &&
          edition_slots.any? { |slot| slot["recording_mbid"] == candidate["id"] && slot["title"] == surface.track }
      end
      evidence["review_mbid"] = supported.first["id"] if supported.one? && evidence.dig("edition", "title") == surface.album
      investigate_established_artist(surface, evidence) if IndependentPublication.enabled?
      complete_assessment(evidence)
    end

    def assess_manual_identifier
      requested = @request.context.fetch("manual_mbid")
      result = @musicbrainz.verify_recording(@session, requested, catalog: true, relationships: true)
      previous = RecordingResolution::Assessment.find_by(id: @request.context["preceding_assessment_id"], group_id: @group&.id)
      lookup = { "requested_mbid" => requested, "preceding_assessment_id" => previous&.id }.compact
      @reassessment_evidence = evidence = { "source_claims" => @claims, "candidates" => [], "manual_identifier" => lookup,
        "discovery_version" => RecordingResolution::Evaluator::DISCOVERY_VERSION }
      data = result["data"]
      unless data && data["id"] == (result["redirected_to"] || requested)
        return complete("incomplete", "MusicBrainz did not verify this recording identifier.") { write_assessment(evidence) }
      end

      id = data.fetch("id")
      evidence["candidates"] = [ data ]
      evidence["manually_verified_mbid"] = id
      lookup["prior_findings"] = RecordingResolution::ManualIdentifier.prior_findings(previous&.evidence || {}, id)
      if (credits = Array(data["artist-credit"])).one?
        lookup["artist_aliases"] = manual_artist_aliases(credits.first.dig("artist", "id"))
      end
      evidence["recording_publications"] = { id => { "verified_recording" => data } }
      investigate_publication(@surface, evidence)
      complete_assessment(evidence)
    end

    def manual_artist_aliases(id)
      @musicbrainz.artist_aliases(@session, id)
    rescue RecordingResolution::ProviderError => error
      raise if error.deferred

      []
    end

    def investigate_established_artist(surface, evidence)
      local = Artist.where("lower(name) = ?", surface.artist.downcase).where(id:
        CatalogExternalIdentity.where(provider: "spotify", entity_kind: "artist").select(:artist_id)).limit(2).pluck(:id)
      return unless local.one?

      ids = Array(evidence["candidates"]).flat_map { |candidate| Array(candidate["artist-credit"]).first(1) }
        .select { |credit| RecordingResolution::DiscoveryTitle.match?(surface.artist, credit["name"]) }
        .filter_map { |credit| credit.dig("artist", "id") }.uniq
      return unless ids.one? && ExternalIdentity.musicbrainz_targets("artist", ids).empty?

      artist = @musicbrainz.catalog_artist(@session, ids.first)
      evidence["verified_provider_artists"] = [ artist ] if artist && artist["id"] == ids.first
    rescue RecordingResolution::ProviderError => error
      evidence["provider_artist_lookup_pending"] = { "mbid" => ids.first, "http_status" => error.http_status }.compact
    end

    def retained_contextual_candidates(surface, artist_mbid)
      base = RecordingResolution::DiscoveryTitle.contextual_base(surface.track)
      return unless base && @group && @request.context["manual_mbid"].blank?

      recent = RecordingResolution::Assessment.where(group_id: @group.id, actor: "catalog_workspace")
        .where("jsonb_path_exists(evidence, '$.candidates[*].adaptive_search.query')").order(id: :desc).limit(5)
      recent.each do |assessment|
        candidates = Array(assessment.evidence["candidates"]).filter_map do |candidate|
          search = candidate["adaptive_search"]
          next unless search&.fetch("query", nil).present? &&
            RecordingResolution::DiscoveryTitle.match?(base, search["title"]) &&
            RecordingResolution::DiscoveryTitle.match?(base, candidate["title"]) &&
            Clients::Musicbrainz::MBID.match?(candidate["id"].to_s)

          primary = Array(candidate["artist-credit"]).first
          next unless primary && RecordingResolution::DiscoveryTitle.match?(surface.artist, primary["name"])
          next if artist_mbid.present? && primary.dig("artist", "id") != artist_mbid

          candidate.merge("adaptive_search" => search.merge("strategy" => "contextual_suffix"))
        end
        next if candidates.empty?

        queries = candidates.filter_map { |candidate| candidate.dig("adaptive_search", "query") }.uniq
        prior_requests = Array(assessment.evidence["requests"]) + Array(assessment.evidence.dig("retained_recording_lookup", "requests"))
        requests = prior_requests.select do |request|
          request["provider"] == "musicbrainz" && request["endpoint"] == "/ws/2/recording" &&
            queries.include?(request.dig("parameters", "query"))
        end.uniq
        next if requests.empty?

        return [ candidates, { "assessment_id" => assessment.id, "requests" => requests } ]
      end
      nil
    end

    def retained_qualification?(assessment)
      evidence = assessment.evidence
      histories = evidence.fetch("recording_publications", {})
      @request.context["manual_mbid"].blank? && @request.context["release_mbid"].blank? &&
        !RecordingResolution::ReleaseReview.new(evidence).policy && !evidence["partial"] &&
        Array(evidence["candidates"]).any? &&
        (Array(evidence["construction_editions"]).any? ||
          evidence.fetch("review_tracklists", {}).values.any? { |row| row["state"] == "complete" }) &&
        evidence["discovery_version"] == RecordingResolution::Evaluator::DISCOVERY_VERSION &&
        histories.values.any? do |history|
          history["verified_recording"].present? && !publication_incomplete?(history) &&
            !RecordingResolution::RecordingOrigins.current?(history)
        end
    end

    def qualified_album_unchecked?(surface, evidence)
      title = RecordingResolution::DiscoveryTitle
      title.album_base(surface.album) != surface.album && Array(evidence["construction_editions"]).none? do |edition|
        title.release_context?(surface.album, edition)
      end
    end

    def pending_album_editions(evidence)
      ids = Array(evidence["pending_album_editions"]) | Array(evidence["release_lookup_errors"]).pluck("edition_mbid")
      ids.select { |id| Clients::Musicbrainz::MBID.match?(id.to_s) }
    end

    def reusable_discovery?(assessment)
      evidence = assessment.evidence
      !@request.context["retry_failed_investigation"] && !evidence["partial"] &&
        RecordingResolution::Assessment::REUSABLE_DISCOVERY_VERSIONS.include?(assessment.version) &&
        evidence["discovery_version"] == RecordingResolution::Evaluator::DISCOVERY_VERSION &&
        evidence.fetch("recording_publications", {}).values.any? { |history| publication_incomplete?(history) } &&
        Array(evidence["recording_search_failures"]).empty? && Array(evidence["candidates"]).any?
    end

    def complete_assessment(evidence)
      if @request.context["contribution_draft_id"]
        pending = Array(evidence["release_lookup_errors"]).find do |row|
          row["edition_mbid"] == @request.context["release_mbid"] && (row["awaiting_publication"] || row["http_status"].in?([ 429, 503 ]))
        end
        if pending
          raise RecordingResolution::ProviderError.new(pending.fetch("message"),
            http_status: pending["http_status"], retry_at: (16.minutes.from_now if pending["awaiting_publication"]))
        end
      end

      if (draft_id = @request.context["contribution_draft_id"])
        returned = Array(evidence["construction_editions"]).find { |row| row["id"] == @request.context["release_mbid"] }
        draft = MusicbrainzContributionDraft.find_by(id: draft_id, user_id: @request.context["requester_id"],
          scrobble_id: @request.context["observation_id"])
        if returned && draft
          seed = Musicbrainz::ReleaseSeed.new(draft.fields)
          edition = Edition.new(returned, returned.fetch("id"))
          conflicts = seed.publication_conflicts(edition)
          evidence["contribution_review"] = { "draft_id" => draft.id, "edition_mbid" => returned["id"],
            "work_id" => @request.id, "conflicts" => conflicts }
          fingerprint = Musicbrainz::ReleaseSeed.edition_fingerprint(edition)
          if conflicts.any? && @request.context["approved_contribution_edition"] != fingerprint
            return complete("incomplete", "Returned publication differs from the reviewed draft: #{conflicts.join(', ')}.") { write_assessment(evidence) }
          end
          if @request.context["contribution_scope"] == "surface"
            begin
              return complete do
                assessment = write_assessment(evidence)
                Musicbrainz::ContributionResolution.new(@request, assessment, draft, edition, store: @store).apply!
              end
            rescue Store::Unverified, ActiveRecord::StaleObjectError, ActiveRecord::RecordNotFound => error
              message = error.is_a?(Store::Unverified) ? error.message : "The contribution needs review because access or the decision changed."
              return complete("incomplete", message) { write_assessment(evidence) }
            end
          end
        end
      end
      incomplete = evidence.fetch("recording_publications", {}).values.select { |history| publication_incomplete?(history) }
      message = if incomplete.any?
        errors = incomplete.flat_map { |history| history.fetch("group_errors", {}).values + [ history["error"], history["optional_error"] ].compact }
        status = errors.filter_map { |error| error["http_status"] }.uniq
        detail = errors.filter_map { |error| error["reason"] }.uniq
        missing = incomplete.flat_map { |history| history.fetch("edition_errors", {}).keys }.uniq.first(3)
        [ "Original release verification is incomplete.", *detail.map { |reason| "#{reason}." },
          ("Unchecked release editions: #{missing.join(', ')}." if missing.any?),
          ("MusicBrainz HTTP #{status.join(', ')}." if status.any?) ].compact.join(" ")
      end
      if Array(evidence["release_lookup_errors"]).any?
        details = evidence["release_lookup_errors"].map do |failure|
          "Edition #{failure.fetch('edition_mbid')}: #{failure.fetch('message')}."
        end
        message = [ "Release verification is incomplete.", *details, message ].compact.join(" ")
      end
      if Array(evidence["recording_search_failures"]).any?
        message = [ "Recording search was incomplete. Useful evidence was retained.", message ].compact.join(" ")
      end
      ranks = RecordingResolution::Ranking.call(@surface, evidence, source_hints: true)
      if RecordingResolution::Ranking.incompatible_versions_only?(ranks)
        evidence["version_coverage_gap"] = true
        message = [ "The available recordings differ from the reported version. A matching recording still needs verification.", message ].compact.join(" ")
      end
      complete(message ? "incomplete" : "imported", message) { write_assessment(evidence) }
    end

    def assess_track_provenance
      mbid, assessment_id = @request.context.values_at("provenance_mbid", "provenance_assessment_id")
      prior = RecordingResolution::Assessment.where(group_id: @group.id)
      source = prior.find_by(id: assessment_id)
      unless source && RecordingResolution::ReleaseProvenance.checked_recording?(source.evidence, mbid)
        return complete("incomplete", "The recording is no longer supported by checked edition evidence.")
      end

      retained = Array(source.evidence["construction_editions"])
      counterparts = RecordingResolution::ReleaseProvenance.possible_counterparts(source.evidence, mbid)
      history = RecordingResolution::RecordingProvenance.new(@musicbrainz, @session).call(mbid, retained:, counterparts:)
      history["requests"] = @session.provenance
      complete do
        latest = prior.order(id: :desc).first!
        publications = latest.evidence.fetch("additional_recording_publications", {})
        evidence = latest.evidence.merge("additional_recording_publications" => publications.merge(mbid => history))
        digest = Digest::SHA256.hexdigest(evidence.to_json)
        prior.create_or_find_by!(version: latest.version, digest:) do |row|
          row.actor = "catalog_workspace"
          row.evidence = evidence
        end
      end
    end

    def retry_pending_publications(evidence)
      histories = evidence.fetch("recording_publications")
      ids = histories.select { |_, history| publication_incomplete?(history) }.keys
      return if ids.empty?

      @reassessment_evidence = evidence
      evidence["reassessment"]["pending_publication_retries"] = ids
      origins = RecordingResolution::RecordingOrigins.new(@musicbrainz, @session)
      retained = Array(evidence["construction_editions"])
      histories = histories.dup
      ids.each do |id|
        previous = histories.fetch(id)
        next if RecordingResolution::RecordingOrigins.current?(previous)

        histories[id] = origins.from_retained(id, previous, retained) || previous
      end
      evidence["recording_publications"] = histories
      result = origins.call(ids, retained:, previous: histories, album: @surface.album)
      evidence.merge!(result.merge("recording_publications" => merge_publications(histories, result.fetch("recording_publications"))))
    end

    def merge_publications(previous, fresh)
      previous.merge(fresh) do |_, retained, updated|
        next updated unless publication_incomplete?(updated) && RecordingResolution::RecordingOrigins.current?(retained)

        retained.merge(updated).merge("original_groups" => Array(retained["original_groups"]) | Array(updated["original_groups"]),
          "edition_coverage" => retained.fetch("edition_coverage", {}).merge(updated.fetch("edition_coverage", {})))
      end
    end

    def publication_incomplete?(history)
      history["pending"] || history["appearance_browse_incomplete"] || history["optional_error"] || Array(history["pending_groups"]).any?
    end

    def investigate_publication(surface, evidence)
      evidence["contextual_ranking"] = true
      # Appearance evidence belongs to the investigation, but it cannot decide
      # which otherwise plausible identities get a publication lookup.
      independent = evidence.except("edition", "slots", "review_tracklists").merge(
        "candidates" => Array(evidence["candidates"]).map { |candidate| candidate.except("release_discovery", "local_release_context", "releases") })
      ids = RecordingResolution::Ranking.call(surface, independent, source_hints: true).filter_map do |rank|
        inputs = rank.fetch("inputs")
        rank["recording_mbid"] if inputs.dig("title", "state") == "positive" && inputs.dig("artist_name", "state") == "positive"
      end
      # A checked track caption can identify a split movement even when its
      # recording title omits the section prefix used in the source.
      caption_ranks = RecordingResolution::Ranking.call(surface, evidence, source_hints: true)
      incompatible = caption_ranks.filter_map do |rank|
        rank["recording_mbid"] if rank.dig("inputs", "version", "state") == "contradictory"
      end
      caption_ids = caption_ranks.filter_map do |rank|
        inputs = rank.fetch("inputs")
        appearance = inputs.dig("catalog_release_appearance", "provenance")
        if (appearance&.fetch("relationship", nil) == "matching_catalog_caption" ||
            inputs.dig("relevant_publication", "weight").to_i.positive?) &&
            inputs.dig("title", "state") == "positive" && inputs.dig("artist_name", "state") == "positive"
          rank["recording_mbid"]
        end
      end
      matched_ids = Array(evidence["candidates"]).filter_map do |candidate|
        candidate["id"] if candidate["release_discovery"]
      end
      album_references = Array(evidence["candidates"]).filter_map do |candidate|
        candidate["id"] if Array(candidate["releases"]).any? do |edition|
          RecordingResolution::DiscoveryTitle.release_context?(surface.album, edition)
        end
      end
      ordered = caption_ids | (matched_ids & ids) | (album_references & ids) | ids
      ids = ((ordered - incompatible) + (ordered & incompatible)).first(RecordingResolution::Workspace::REVIEW_CANDIDATES)
      ids |= Array(evidence["manually_verified_mbid"])
      if @request.context["contribution_draft_id"]
        ids |= Array(evidence["candidates"]).filter_map do |candidate|
          candidate["id"] if candidate.dig("release_discovery", "id") == @request.context["release_mbid"]
        end
      end

      previous = RecordingResolution::Assessment.where(group_id: @group&.id, created_at: 1.day.ago..)
        .where("evidence ? 'recording_publications'").order(id: :desc).pick(:evidence) || {}
      evidence["additional_recording_publications"] = previous["additional_recording_publications"] if previous.key?("additional_recording_publications")
      saved = {}
      if previous["discovery_version"] == RecordingResolution::Evaluator::DISCOVERY_VERSION
        saved = previous.fetch("recording_publications", {}).slice(*ids).reject do |_, history|
          !RecordingResolution::RecordingOrigins.current?(history) || history["checked_at"].to_s < 1.day.ago.utc.iso8601 || !history.key?("verified_recording") || publication_incomplete?(history) ||
            (Array(history["original_groups"]).any? && !history.key?("edition_coverage"))
        end
      end
      # Reuse checked tracklists even if another lookup left the history incomplete.
      retained = (Array(previous["construction_editions"]) + Array(evidence["construction_editions"])).uniq { |edition| edition["id"] }
      origins = RecordingResolution::RecordingOrigins.new(@musicbrainz, @session)
      prior_histories = (@previous_publication_evidence || {}).fetch("recording_publications", {})
        .merge(previous.fetch("recording_publications", {})).merge(evidence.fetch("recording_publications", {}))
      (ids - saved.keys).each do |id|
        history = prior_histories.fetch(id, {})
        next if RecordingResolution::RecordingOrigins.current?(history) || publication_incomplete?(history)

        rebuilt = origins.from_retained(id, history, retained)
        saved[id] = rebuilt if rebuilt
      end
      evidence["recording_publications"] = saved
      evidence["construction_editions"] = retained
      if saved.any?
        evidence["reused_publication_requests"] =
          (Array(evidence["reused_publication_requests"]) + Array(previous["reused_publication_requests"]) + Array(previous["requests"])).uniq
      end
      result = origins.call(ids - saved.keys, retained:, previous: prior_histories, album: surface.album)
      evidence.merge!(result.merge("recording_publications" => saved.merge(result.fetch("recording_publications"))))
    end

    def persist_assessment_failure(error, stopped)
      return if @request.context["provenance_mbid"]

      evidence = @reassessment_evidence || @evaluator&.evidence || { "source_claims" => @claims }
      evidence["retained_recording_lookup"] = @retained_recording_lookup if @retained_recording_lookup
      evidence["reasons"] ||= []
      evidence["reason_details"] ||= {}
      code = error.terminal ? "provider_request_stopped" : "provider_temporarily_unavailable"
      evidence["reasons"] << code
      evidence["reason_details"][code] = (@session.current_request || {}).merge(
        "message" => error.message, "http_status" => error.http_status,
        "retry_exhausted" => stopped && !error.terminal).compact
      evidence["partial"] = true
      write_assessment(evidence)
    end

    def write_assessment(evidence)
      if IndependentPublication.enabled? && (identity = InvestigationIdentity.call(evidence, provenance: @session.provenance))
        evidence["provider_identity_review"] = identity
      end
      evidence["contextual_ranking"] = true
      evidence["canonical_publication"] = @canonical_publication if @canonical_publication.present?
      evidence["title_interpretation"] ||= RecordingResolution::TitleInterpretation.call(@surface.track)
      if @session.respond_to?(:diagnostics)
        evidence["research_diagnostics"] = @session.diagnostics
      end
      local_contexts = Array(@local_candidates).index_by { |candidate| candidate["id"] }
      provider_candidates = Array(evidence["candidates"]).map do |candidate|
        verified = evidence.dig("recording_publications", candidate["id"], "verified_recording") || {}
        candidate.merge(local_contexts.fetch(candidate["id"], {}).slice("local_release_context")).merge(verified.slice("video"))
      end
      verified = evidence["verified_recording"]
      evidence = evidence.merge("candidates" => [ *provider_candidates, *@local_candidates ].uniq { |candidate| candidate["id"] })
      if verified
        local = local_contexts.fetch(verified["id"], {})
        publication = evidence.dig("recording_publications", verified["id"], "verified_recording") || {}
        evidence["verified_recording"] = verified.merge(local.slice("local_release_context")).merge(publication.slice("video"))
      end
      evidence["ranking"] = RecordingResolution::Ranking.call(@surface, evidence, source_hints: true)
      evidence["ranking_version"] = evidence["ranking"].first&.fetch("version") || RecordingResolution::Ranking::VERSION
      group = @group || RecordingResolution::Group.create_or_find_by!(surface_id: @surface.id,
        version: RecordingResolution::Ledger::VERSION, claims: @claims)
      digest = Digest::SHA256.hexdigest(evidence.to_json)
      RecordingResolution::Assessment.create_or_find_by!(group_id: group.id, version: RecordingResolution::Assessment::INTERPRETATION_VERSION, digest:) do |row|
        row.actor = "catalog_workspace"
        row.evidence = evidence.merge("requests" => @session.provenance)
      end
    end
  end
end
