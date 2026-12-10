class ResolutionWorkspaceController < ApplicationController
  include PlaysReviewNavigation
  content_security_policy(only: :submit_contribution) { |policy| policy.form_action :self, "https://musicbrainz.org" }
  rate_limit to: 5, within: 1.minute, only: :search_publication_sources
  before_action :workspace
  before_action :observation, except: :index
  before_action :authorize_management, only: %i[contribution retrieve_contribution search_publication_sources prepare_contribution submit_contribution resume_contribution investigate decide attribute_surface review_song independent_publication retrieve_independent_publication preview_independent_publication confirm_independent_publication defer release_batch confirm_release_batch retain_configuration admit_adjacent_release select_reviewed_configuration]

  def index
    @filter = params[:filter].presence_in(RecordingResolution::Workspace::FILTERS)
    unless params[:view] == "all" || @filter || params[:before].present?
      no_store
      @dashboard_mode = true
      projection = RecordingResolution::Dashboard.new(current_user)
      @dashboard = projection.read
      @dashboard_refreshing = projection.refreshing
      if request.format.turbo_stream?
        version = helpers.resolution_dashboard_version(@dashboard, @dashboard_refreshing)
        return head :no_content if params[:version] == version

        return render turbo_stream: turbo_stream.replace("personal_resolution_dashboard", partial: "resolution_workspace/dashboard",
          locals: { snapshot: @dashboard, refreshing: @dashboard_refreshing })
      end
      return
    end

    result = @workspace.list(filter: @filter, before_id: params[:before].to_i, before_count: params[:before_count].to_i)
    @rows = result.first(RecordingResolution::Workspace::PAGE)
    if result.size > @rows.size
      @next_page = @rows.last.first
      @next_count = @rows.last[4] if @filter == "unresolved"
    end
  end

  def show
    @observation = @workspace.matching(@observation).find(params[:play]) if params[:play].present?
    @may_manage_observation = current_user.managed_archive_grants.exists?(lastfm_account_id: @observation.lastfm_account_id)
    @surface = @workspace.surface(@observation)
    ids, @observations_count = @workspace.matching_page(@observation, before_id: params[:before])
    @next_scrobble = ids.pop && ids.last if ids.size > RecordingResolution::Workspace::PAGE
    @scrobbles = RecordingResolution::Ledger.effective(current_user).where(id: ids).order(played_at: :desc, id: :desc).to_a
    @history = @workspace.history(@surface)
    @surface_head = @history.find_by(user_id: current_user.id, scrobble_id: nil)
    @inherited_head = @surface_head unless @surface_head&.mode == "inherit"
    @inherited_head ||= @history.find_by(user_id: nil, scrobble_id: nil)
    @exception_heads = @history.where(user_id: current_user.id, scrobble_id: @scrobbles.map(&:id)).group_by(&:scrobble_id).transform_values(&:first)
    @selected_scrobble = @observation
    @assessments = @workspace.assessments(@surface)
    @assessment = if params[:assessment].present?
      @assessments.find(params[:assessment])
    else
      claims = (@selected_scrobble || @observation).payload.slice(*RecordingResolution::PilotRunner::CLAIM_FIELDS)
      matching_claims = RecordingResolution::Group.where(claims:).select(:id)
      @assessments.where(group_id: matching_claims)
        .reorder(Arel.sql("(evidence->>'partial' IS NOT DISTINCT FROM 'true') ASC"), id: :desc).first
    end
    older = params[:assessment_before].to_i
    assessment_history = older.positive? ? @assessments.where("id < ?", older) : @assessments
    @assessment_history = assessment_history.select(:id, :created_at).limit(21).to_a
    @next_assessment = @assessment_history.pop && @assessment_history.last.id if @assessment_history.size > 20
    target = @selected_scrobble || @observation
    investigation = RecordingResolution::Investigation.new(current_user, target)
    group = investigation.group(@surface)
    @assessment_request = CatalogImport.latest(RecordingResolution::Investigation::KIND, group.id) if group
    legacy_request = CatalogImport.latest("assessment", @surface.id) if @assessment_request.nil? && @surface
    @assessment_request ||= legacy_request if legacy_request&.active?
    @ranking = if @assessment
      if params[:assessment].present? && @assessment.evidence["ranking"]
        @assessment.evidence["ranking"]
      else
        RecordingResolution::Ranking.call(@surface, @assessment.evidence, source_hints: true)
      end
    else
      []
    end
    @review_releases = RecordingResolution::ReviewRelease.for_assessment(@assessment)
    @assessment_matches_claims = params[:assessment].blank? || assessment_matches_claims?(@assessment, target)
    if @may_manage_observation && @assessment && @assessment_matches_claims
      review = RecordingResolution::ListenerReleaseReview.new(current_user, target, @assessment)
      if (ranking = review.ranked(@surface))
        @ranking = ranking
        @listener_ranking_token = review.token(@ranking)
      end
    end
    if params[:section] == "evidence" && @may_manage_observation && @assessment && @assessment_matches_claims
      @release_configurations = configurations_for(@assessment)
      @adjacent_programs = adjacent_programs_for(@assessment)
    end
    display_evidence = @assessment&.evidence || {}
    display_evidence = display_evidence.except("verified_recording") if RecordingResolution::Ranking::SOURCE_HINTS_VERSIONS.include?(@ranking.first&.fetch("version"))
    legacy_candidates = RecordingResolution::Workspace.candidate_evidence(display_evidence).index_by { |candidate| candidate["id"] }
    @candidates = @ranking.filter_map { |rank| legacy_candidates[rank["recording_mbid"]] }.uniq { |candidate| candidate.fetch("id") }
    @catalog_context = RecordingResolution::CatalogContext.new(@candidates)
    current = @scrobbles.find { |play| play.id == target.id } || RecordingResolution::Ledger.effective(current_user).find(target.id)
    @current_decision = @inherited_head
    @current_song = Song.find_by(id: current.explicit_song_id) if current.explicit_song_id
    if (@assessment.nil? || @assessment.evidence["partial"]) && @assessment_request.nil? && @inherited_head&.recording_id.nil? && !@current_song && @may_manage_observation &&
        params[:assessment].blank? && params[:before].blank? && params[:history_before].blank?
      @assessment_request = investigation.request
    end
    if @assessment && @assessment_matches_claims
      @release_review = RecordingResolution::ReleaseReview.new(@assessment.evidence)
      if @assessment.version.start_with?("workspace-evidence-") &&
          @assessment.version != RecordingResolution::Assessment::INTERPRETATION_VERSION && @may_manage_observation &&
          params[:assessment].blank? && !@current_song && !@assessment_request&.active? &&
          ![ request.headers["Purpose"], request.headers["Sec-Purpose"] ].compact.any? { |value| value.include?("prefetch") }
        @assessment_request = investigation.request(refresh: true, reassessment: @assessment, automatic: true) || @assessment_request
      end
    end
    @assessment_request ||= legacy_request
    if @assessment_request && @assessment_request.state != "imported" && params[:assessment].blank?
      @previous_completed_investigation = CatalogImport.where(kind: @assessment_request.kind,
        entity_id: @assessment_request.entity_id, state: "imported").where(id: ...@assessment_request.id).order(id: :desc).first
    end
    if @selected_scrobble
      @selected_head = @history.find_by(user_id: current_user.id, scrobble_id: @selected_scrobble.id)
    end
    if params[:section] == "evidence" && @may_manage_observation && @assessment && @assessment_matches_claims
      @song_review = RecordingResolution::SongReview.new(@assessment, @ranking)
    end
    @current_recording_id = @inherited_head&.recording_id
    overrides = protected_plays(@surface).where(scrobble_id: @workspace.matching(target).select(:id)).reorder(nil).group(:mode, Arel.sql("song_id IS NOT NULL")).count
    @override_count = overrides.values.sum
    @affected_count = @observations_count - @override_count
    @inheriting_count = (@current_recording_id || @inherited_head&.song_id) ? @affected_count : 0
    @unresolved_count = @affected_count - @inheriting_count + overrides.fetch([ "unresolved", false ], 0)
    @current_recording = Recording.find_by(id: @current_recording_id) if @current_recording_id
    effective_decision = @history.find_by(id: current.effective_recording_decision_id) if current.effective_recording_decision_id
    if @may_manage_observation && current.effective_recording_id && effective_decision&.user_id == current_user.id &&
        !effective_decision.evidence.key?("release_batch")
      @batch_releases = Release.joins(:catalog_track_slots).where(catalog_track_slots: { recording_id: current.effective_recording_id })
        .where.not(catalog_verified_at: nil).distinct.order(:id).limit(5)
    end
    @history = @history.where("id < ?", params[:history_before].to_i) if params[:history_before].to_i.positive?
    @history = @history.limit(21).to_a
    recording_ids = @scrobbles.map(&:effective_recording_id) + @history.map(&:recording_id) + [ @inherited_head&.recording_id ]
    @recordings = Recording.where(id: recording_ids.compact.uniq).index_by(&:id)
    @next_history = @history.pop && @history.last.id if @history.size > 20
  end

  def contribution
    @draft = params[:draft].present? ? contribution_drafts.find(params[:draft]) : contribution_drafts.order(id: :desc).first
    @fields = @draft&.fields || @observation.payload.slice("album_name", "artist_name").transform_keys { |key| key == "album_name" ? "title" : "artist" }
    @returned_mbid = params[:release_mbid].to_s.downcase if @draft && Clients::Musicbrainz::MBID.match?(params[:release_mbid].to_s)
    authorization = contribution_callback_verifier.verified(params[:handoff].to_s, purpose: current_user.id)
    if @returned_mbid && authorization.is_a?(Hash) && authorization["draft"] == @draft.id
      return verify_contribution(@draft, @returned_mbid, resolve_matching: authorization["resolve_matching"] == true)
    end

    if @draft && (work = contribution_work(@draft))
      if work.context["contribution_resolved"] == true
        return redirect_to(confirmed_resolution_return_path(@observation) || resolution_surface_path(@observation), notice: "Contribution verified and matching plays resolved.")
      end
      @contribution_work = work
      @contribution_assessment = contribution_assessment(work)
    end

    set_contribution_context
    render :contribution
  end

  def search_publication_sources
    @draft = contribution_drafts.find(params[:draft]) if params[:draft].present?
    artist, album = @observation.payload.values_at("artist_name", "album_name")
    @fields = @draft&.fields || { "title" => album, "artist" => artist }
    @external_publication_search = PublicationEvidence::Search.call(artist:, album:)
    set_contribution_context
    render :contribution
  end

  def retrieve_contribution
    source = params[:source].to_s
    preparation = PublicationEvidence::Preparation.call(source, context: publication_preparation_context)
    if (fields = preparation&.fetch(:reviewed, nil))
      draft = contribution_drafts.create!(fields:)
      return redirect_to contribution_resolution_surface_path(@observation, draft: draft.id), status: :see_other
    end

    @fields = { "title" => @observation.payload["album_name"], "artist" => @observation.payload["artist_name"], "source" => source }
    acquired = preparation&.fetch(:fields, nil) || {}
    @fields.merge!(acquired.slice("title", "date"))
    @fields["source"] = preparation[:evidence_url] if preparation&.key?(:evidence_url)
    @fields["artist"] = acquired["credits"].split(" | ", 2).first if acquired["credits"]
    if acquired["tracks"]
      @fields["tracklist"] = acquired["tracks"].lines.map { |row| row.strip.split(" | ", 3).first(2).join(" | ").sub(/\.\d{1,3}\z/, "") }.join("\n")
    end
    @publication_caption = preparation&.fetch(:caption, nil)
    @manual_contribution = true
    flash.now[:alert] = "Review the publication and complete any missing facts."
    set_contribution_context
    render :contribution, status: :unprocessable_content
  end

  def prepare_contribution
    input = params.expect(contribution: %i[title artist artist_mbid additional_credits release_group type format date source note tracklist])
    @seed = Musicbrainz::ReleaseSeed.new(input.to_h)
    @fields = @seed.fields
    if @seed.errors.any?
      @manual_contribution = true
      set_contribution_context
      return render :contribution, status: :unprocessable_content
    end

    draft = contribution_drafts.create!(fields: @fields)
    redirect_to contribution_resolution_surface_path(@observation, draft: draft.id), status: :see_other
  end

  def submit_contribution
    @draft = contribution_drafts.find(params[:draft])
    @editor_seed = Musicbrainz::ReleaseSeed.new(@draft.fields)
    raise ActionController::BadRequest if @editor_seed.errors.any?

    handoff = contribution_callback_verifier.generate(
      { "draft" => @draft.id, "resolve_matching" => params[:resolve_matching] == "1" },
      purpose: current_user.id, expires_in: 7.days)
    @editor_callback = "#{request.base_url}#{contribution_resolution_surface_path(@observation, draft: @draft.id, handoff:)}"
    render :contribution_handoff
  end

  def resume_contribution
    draft = contribution_drafts.find(params[:draft])
    if params[:previous_work].present?
      work = contribution_work(draft)
      raise ActiveRecord::RecordNotFound unless work

      unless params[:previous_work] == work.id.to_s
        return redirect_to contribution_resolution_surface_path(@observation, draft: draft.id), status: :see_other
      end

      approval = nil
      if params[:accept_correction] == "1"
        assessment = contribution_assessment(work)
        raise ActiveRecord::RecordNotFound unless assessment && params[:reviewed_assessment] == assessment.id.to_s

        data = Array(assessment.evidence["construction_editions"]).find { |edition| edition["id"] == work.context["release_mbid"] }
        raise ActiveRecord::RecordNotFound unless data

        approval = Musicbrainz::ReleaseSeed.edition_fingerprint(CanonicalCatalog::Edition.new(data, data.fetch("id")))
      end
      return verify_contribution(draft, work.context.fetch("release_mbid"),
        resolve_matching: work.context["contribution_scope"] == "surface", retry_work: work, approval:)
    end

    value = params[:release_mbid].to_s.strip
    match = %r{\Ahttps://musicbrainz\.org/release/([0-9a-f-]+)\z}i.match(value)
    mbid = (match ? match[1] : value).downcase
    unless Clients::Musicbrainz::MBID.match?(mbid)
      return redirect_to contribution_resolution_surface_path(@observation, draft: draft.id),
        alert: "Enter a MusicBrainz release URL or identifier.", status: :see_other
    end

    verify_contribution(draft, mbid)
  end

  def investigate
    if params[:reassess] == "1"
      current = @workspace.assessments(@workspace.surface(@observation)).find(params[:assessment_id])
      raise ActiveRecord::RecordNotFound unless assessment_matches_claims?(current, @observation)

      work = RecordingResolution::Investigation.new(current_user, @observation).request(refresh: true, reassessment: current)
      feedback = work ? { notice: "Investigation requested. Progress appears below." } : { alert: "Investigation is unavailable." }
      return redirect_to resolution_surface_path(@observation, candidate: params[:candidate].presence,
        equivalence_reference: params[:equivalence_reference].presence), status: :see_other, **feedback
    end

    manual = RecordingResolution::ManualIdentifier.parse(params[:manual_mbid])
    if params.key?(:manual_mbid) && !manual
      return redirect_to resolution_surface_path(@observation), alert: "Enter a MusicBrainz Recording MBID or recording URL.", status: :see_other
    end
    provenance_mbid = params[:provenance_mbid].presence
    if provenance_mbid
      assessment = @workspace.assessments(@workspace.surface(@observation)).find(params[:assessment_id])
      unless assessment_matches_claims?(assessment, @observation) &&
          RecordingResolution::ReleaseProvenance.checked_recording?(assessment.evidence, provenance_mbid)
        return redirect_to resolution_surface_path(@observation), alert: "Select a recording from a checked edition.", status: :see_other
      end
    end
    release_mbid = params[:release_mbid].presence
    if release_mbid
      assessment = @workspace.assessments(@workspace.surface(@observation)).find(params[:assessment_id])
      references = RecordingResolution::Workspace.candidates(assessment).flat_map do |candidate|
        Array(candidate["releases"]).pluck("id") + [ candidate.dig("release_discovery", "id"), candidate.dig("local_release_context", "edition_mbid") ]
      end
      references << assessment.evidence.dig("edition", "id")
      unless assessment_matches_claims?(assessment, @observation) &&
          Clients::Musicbrainz::MBID.match?(release_mbid.to_s) && references.include?(release_mbid)
        return redirect_to resolution_surface_path(@observation), alert: "Select a supporting release from this assessment.", status: :see_other
      end
    end
    work = RecordingResolution::Investigation.new(current_user, @observation).request(refresh: true, manual_mbid: manual, release_mbid:, provenance_mbid:, provenance_assessment_id: assessment&.id)
    if manual && work&.context&.fetch("manual_mbid", nil) != manual
      alert = work ? "Wait for the current investigation to finish, then submit the recording identifier again." : "Investigation is unavailable."
      return redirect_to resolution_surface_path(@observation), alert:, status: :see_other
    end
    redirect_to resolution_surface_path(@observation, play: params[:play].presence, candidate: manual || params[:candidate].presence,
      equivalence_reference: params[:equivalence_reference].presence, source_recording: provenance_mbid, anchor: ("release-provenance" if provenance_mbid)), status: :see_other
  end

  def independent_publication
    return head :not_found unless CanonicalCatalog::IndependentPublication.enabled?

    @publication_fields = publication_suggestions
  end

  def retrieve_independent_publication
    return head :not_found unless CanonicalCatalog::IndependentPublication.enabled?

    entered = independent_publication_fields
    @publication_fields = publication_suggestions.merge(entered)
    source = entered["source_url"] || params[:source]
    preparation = PublicationEvidence::Preparation.call(source, context: publication_preparation_context)
    unless preparation
      flash.now[:alert] = "Enter a public HTTPS publication URL."
      return render :independent_publication, status: :unprocessable_content
    end

    acquired = PublicationEvidence::Preparation.admission_fields(preparation)
    @publication_fields = @publication_fields.merge(acquired.except("credits", "tracks", "track_count").compact_blank)
    @publication_fields["source_url"] = preparation.fetch(:source_url)
    if acquired["credits"].present?
      previous = Array(@publication_fields["artists"]).group_by { |row| row["name"].to_s.strip.downcase }
      @publication_fields["artists"] = publication_rows(acquired["credits"], %w[name url join_phrase]).map do |row|
        matches = previous.fetch(row["name"].downcase, [])
        row["artist_id"] = matches.first["artist_id"] if matches.one?
        row
      end
    end
    if acquired["tracks"].present?
      previous = Array(@publication_fields["program"]).group_by { |row| row["title"].to_s.strip.downcase }
      @publication_fields["program"] = publication_rows(acquired["tracks"], %w[title duration url]).map do |row|
        matches = previous.fetch(row["title"].downcase, [])
        matches.one? ? row.merge(matches.first.slice("recording_id", "song_id", "song_url")) : row
      end
    end
    @publication_retrieval_status = preparation[:retrieval_status]
    @publication_checked_count = preparation[:checked_count]
    @publication_retrieved = true
    if acquired.except("source_url").present? || preparation[:caption].present?
      @publication_acquisition = {
        "provider" => preparation[:provider], "publication_url" => preparation.fetch(:source_url),
        "retrieved_at" => Time.current.utc.iso8601, "assertions" => acquired.except("source_url"),
        "retrieval_status" => preparation[:retrieval_status]&.to_s, "checked_count" => preparation[:checked_count]
      }
    end
    if preparation[:corroboration]
      @publication_acquisition = preparation[:corroboration].merge(
        "supplied_url" => preparation.fetch(:source_url), "spotify_caption" => preparation[:caption])
    end
    if @publication_acquisition
      @publication_acquisition_token = independent_publication_verifier.generate(@publication_acquisition,
        purpose: [ "publication-acquisition", current_user.id, @observation.id ], expires_in: 30.minutes)
    end
    render :independent_publication
  end

  def preview_independent_publication
    return retrieve_independent_publication if params[:retrieve] == "1"

    return head :not_found unless CanonicalCatalog::IndependentPublication.enabled?

    @publication_fields = independent_publication_fields
    raise ArgumentError, "Publication evidence is too large" if @publication_fields.to_json.bytesize > 24.kilobytes

    @publication_acquisition_token = params[:publication_acquisition].to_s
    if @publication_acquisition_token.bytesize.between?(1, 64.kilobytes)
      @publication_acquisition = independent_publication_verifier.verified(@publication_acquisition_token,
        purpose: [ "publication-acquisition", current_user.id, @observation.id ])
    end
    if @publication_acquisition && @publication_acquisition.fetch("supplied_url", @publication_acquisition["publication_url"]) == @publication_fields["source_url"]
      count = @publication_acquisition&.dig("assertions", "track_count")
      @publication_fields["track_count"] = count if count
    else
      @publication_acquisition = nil
    end
    @independent_publication = CanonicalCatalog::IndependentPublication.new(@publication_fields)
    @publication_selected_slot = @independent_publication.selection(@observation)
    @publication_targets = @independent_publication.targets(selected: @publication_selected_slot)
    surface = @workspace.surface(@observation)
    head = @workspace.history(surface).find_by(user_id: current_user.id, scrobble_id: nil)
    @publication_count = affected_count(@observation, surface, :surface)
    raise ArgumentError, "There are no inheriting observations to resolve" unless @publication_count.positive?

    @publication_token = independent_publication_verifier.generate(
      { "observation_id" => @observation.id, "fields" => @publication_fields, "head" => head&.id, "count" => @publication_count,
        "targets" => @independent_publication.fingerprint(@publication_targets), "acquisition" => @publication_acquisition },
      purpose: current_user.id, expires_in: 30.minutes)
    render :independent_publication
  rescue CanonicalCatalog::IndependentPublication::Error, CanonicalCatalog::ExternalIdentity::Conflict, ArgumentError => error
    flash.now[:alert] = error.message
    render :independent_publication, status: :unprocessable_entity
  end

  def confirm_independent_publication
    return head :not_found unless CanonicalCatalog::IndependentPublication.enabled?

    token = params[:publication_token].to_s
    review = independent_publication_verifier.verified(token, purpose: current_user.id) if token.bytesize <= 64.kilobytes
    unless review&.fetch("observation_id") == @observation.id && params[:source_checked] == "1"
      raise ArgumentError, "Review and confirm the verified publication evidence"
    end

    publication = CanonicalCatalog::IndependentPublication.new(review.fetch("fields"))
    surface = @workspace.surface(@observation)
    prior = @workspace.assessments(surface).first
    coverage = if prior.nil?
      "unchecked"
    elsif RecordingResolution::InvestigationCoverage.incomplete?(prior.evidence)
      "incomplete"
    else
      "checked"
    end
    publication.admit!(listener: current_user, observation: @observation, workspace: @workspace,
      expected_head: review.fetch("head"), expected_targets: review.fetch("targets"), expected_count: review.fetch("count"),
      research: { "assessment_id" => prior&.id, "musicbrainz_coverage" => coverage,
        "pending_associations" => %w[artist song recording release], "publication_acquisition" => review["acquisition"] }.compact)
    redirect_to confirmed_resolution_return_path(@observation) || resolution_surface_path(@observation),
      notice: "Publication and recording decision saved.", status: :see_other
  rescue CanonicalCatalog::IndependentPublication::Error, CanonicalCatalog::ExternalIdentity::Conflict, ArgumentError => error
    redirect_to resolution_surface_path(@observation), alert: error.message, status: :see_other
  rescue ActiveRecord::StaleObjectError
    redirect_to resolution_surface_path(@observation), alert: "Listening decisions changed. Review the publication again.", status: :see_other
  end

  def attribute_surface
    surface = @workspace.surface(@observation)
    assessment = @workspace.assessments(surface).find(params[:assessment_id])
    raise ArgumentError unless assessment_matches_claims?(assessment, @observation)

    RecordingResolution::Decision.transaction do
      current_user.lock!
      current_user.managed_archive_grants.lock.find_by!(lastfm_account_id: @observation.lastfm_account_id)
      RecordingSourceDecision.lock!
      recording = RecordingResolution::SurfaceAttribution.choices(assessment).find { |choice| choice.id.to_s == params[:recording_id] }
      raise ArgumentError unless recording

      count = affected_count(@observation, surface, :surface)
      unless count.positive? && count.to_s == params[:affected_count]
        raise ActiveRecord::StaleObjectError.new(@observation, "review matching observations")
      end

      RecordingResolution::Ledger.record!(listener: current_user, scrobble: @observation, scope: :surface, mode: "resolved",
        reason: "Surface attribution to an existing recording", recording:, assessment:,
        expected_head: params[:head].presence&.then { |value| Integer(value, 10) },
        metadata: { "affected_scope" => "surface", "affected_count" => count })
    end
    redirect_to confirmed_resolution_return_path(@observation) || resolution_surface_path(@observation),
      notice: "Recording decision saved.", status: :see_other
  rescue ArgumentError, ActiveRecord::StaleObjectError
    redirect_to resolution_surface_path(@observation), alert: "Review the current recording attribution and try again.", status: :see_other
  end

  def decide
    scope = { "surface" => :surface, "scrobble" => :scrobble }.fetch(params[:scope]) { raise ArgumentError }
    mode = (params[:construct_release].present? ? "resolved" : params[:mode]).presence_in(%w[resolved unresolved inherit]) || raise(ArgumentError)
    options = RecordingResolution::DecisionReasons::OPTIONS.fetch(mode)
    code = params[:reason_code].to_s.presence
    comment = params[:comment].to_s.strip.presence
    legacy_reason = params[:reason].to_s.strip.presence
    code ||= RecordingResolution::DecisionReasons::DEFAULTS.fetch(mode) unless legacy_reason
    reason = code ? options.fetch(code) { raise ArgumentError } : legacy_reason
    raise ArgumentError if reason.length > 500 || comment.to_s.length > 500

    target = scope == :scrobble ? @workspace.matching(@observation).find(params[:play_id]) : @observation
    surface = @workspace.surface(@observation)
    assessment = @workspace.assessments(surface).find(params[:assessment_id]) if params[:assessment_id].present?
    raise ArgumentError if assessment && !assessment_matches_claims?(assessment, target)
    if mode == "resolved" && assessment
      review = Array(assessment.evidence.dig("provider_identity_review", "review_required"))
      candidate = RecordingResolution::Workspace.candidate_evidence(assessment.evidence)
        .find { |row| row["id"] == params[:recording_mbid] }
      artist_ids = Array(candidate&.fetch("artist-credit", nil)).map { |credit| credit.dig("artist", "id") }
      if review.any? { |row| row["mbid"] == params[:recording_mbid] || artist_ids.include?(row["mbid"]) }
        raise CanonicalCatalog::Store::Unverified, "Review the conflicting provider identities before confirming this candidate."
      end
    end
    if (params[:publication_recordings].present? || params[:related_publication].present?) &&
        (scope != :surface || mode != "resolved" || params[:construct_release].blank? || params[:resolution_plan].blank?)
      raise ArgumentError
    end
    manual = mode == "resolved" && params[:recording_mbid].present? &&
      assessment&.evidence&.key?("manual_identifier") && assessment.evidence["manually_verified_mbid"] == params[:recording_mbid]
    if manual && (scope != :surface || params[:resolution_plan].blank? || params[:confirm_manual_identifier] != "1")
      raise CanonicalCatalog::Store::Unverified, "Review the MusicBrainz recording and confirm the intended attribution."
    end
    request = nil
    ActiveRecord::Base.transaction do
      current_user.lock!
      current_user.managed_archive_grants.lock.find_by!(lastfm_account_id: target.lastfm_account_id)
      if mode == "resolved"
        RecordingSourceDecision.lock!
        if params[:equivalence_reference].present? && params[:resolution_plan].blank?
          raise CanonicalCatalog::Store::Unverified, "Review the recording and release before confirming equivalence."
        end
        if params[:resolution_plan].present?
          if params[:latest_release_review] == "1"
            claims = target.payload.slice(*RecordingResolution::PilotRunner::CLAIM_FIELDS)
            group_ids = RecordingResolution::Group.where(claims:).select(:id)
            latest = @workspace.assessments(surface).where(group_id: group_ids)
              .reorder(Arel.sql("(evidence->>'partial' IS NOT DISTINCT FROM 'true') ASC"), id: :desc).first
            raise ActiveRecord::StaleObjectError.new(target, "confirm current release evidence") unless latest == assessment
          end
          reviewed_identity = if (reference = params[:equivalence_reference].presence)
            unless scope == :surface && params[:confirm_equivalence] == "1"
              raise CanonicalCatalog::Store::Unverified, "Confirm the recording equivalence explicitly."
            end

            CanonicalCatalog::RecordingIdentity.review(assessment, params[:recording_mbid], reference)
          end
          plan = CanonicalCatalog::ResolutionPlan.new(assessment, params[:recording_mbid], affected_count(target, surface, scope), identity: reviewed_identity)
          unless ActiveSupport::SecurityUtils.secure_compare(plan.fingerprint, params[:resolution_plan].to_s) &&
              (plan.proposals.empty? ? params[:construct_release].blank? : plan.proposals.any? { |proposal| plan.edition_id(proposal) == params[:construct_release] })
            raise ActiveRecord::StaleObjectError.new(target, "confirm resolution preview")
          end
        end
        if assessment && RecordingResolution::ReleaseReview.new(assessment.evidence).policy &&
            plan && resolution_distinct_recording_count_for(assessment) > 1 && params[:confirm_recording] != "1"
          raise CanonicalCatalog::Store::Unverified, "Confirm the intended recording before applying this surface assignment."
        end
        identity = plan&.identity
        if params[:identity_signature].present?
          identity ||= CanonicalCatalog::RecordingIdentity.new(assessment, params[:recording_mbid])
          unless ActiveSupport::SecurityUtils.secure_compare(identity.fingerprint, params[:identity_signature].to_s)
            raise ActiveRecord::StaleObjectError.new(target, "confirm recording identity")
          end
        end
        recording, context = selection(assessment, target, identity:)
      end
      previous = RecordingResolution::Ledger.effective(current_user).find(target.id)
      ranking = decision_ranking(assessment, surface, target)
      selected_rank = ranking&.find { |entry| entry["recording_mbid"] == params[:recording_mbid] }
      if code == "verified_identifier" && selected_rank&.dig("inputs", "recording_identifier", "state") != "positive"
        raise ArgumentError
      end
      if code == "corroborating_evidence" && selected_rank&.dig("inputs", "edition_slot", "state") != "positive"
        raise ArgumentError
      end
      metadata = { "reason_code" => code, "comment" => comment, "scoring_version" => ranking&.first&.fetch("version"),
        "candidate_scores" => ranking&.map { |row| row.slice("recording_mbid", "score") },
        "previous_effective_recording_id" => previous.effective_recording_id, "previous_effective_decision_id" => previous.effective_recording_decision_id,
        "affected_scope" => scope.to_s, "source_recording_mbid" => (params[:recording_mbid] if recording),
        "review_snapshot" => RecordingResolution::ReviewSnapshot.capture(assessment:, ranking: ranking || [],
          feedback: { "resolved" => "selected", "unresolved" => "unresolved", "inherit" => "inherit" }.fetch(mode),
          candidate_mbid: (params[:recording_mbid] if recording), affected_count: affected_count(target, surface, scope)) }.compact
      if manual
        proposal = plan.proposals.find { |item| plan.edition_id(item) == params[:construct_release] }
        edition = proposal&.construction&.base&.data
        metadata["manual_identifier"] = RecordingResolution::ManualIdentifier.feedback(surface, assessment, params[:recording_mbid],
          edition:, confirms_album: params[:confirm_manual_publication] == "1")
      end
      RecordingResolution::Ledger.record!(listener: current_user, scrobble: target, scope:, mode:, reason:, recording:,
        assessment:, metadata:, expected_head: params[:head].presence&.then { |value| Integer(value) })
      if params[:pending_release_review].present?
        unless scope == :surface && recording && plan && params[:latest_release_review] == "1"
          raise CanonicalCatalog::Store::Unverified, "Pending releases require the current surface review."
        end

        choices = params.expect(pending_release_review: [ :preferred_id, configuration_ids: [], program_ids: [] ])
        CanonicalCatalog::UnifiedReleaseSelection.new(assessment, current_user).apply!(
          configuration_ids: choices[:configuration_ids], preferred_id: choices[:preferred_id],
          program_ids: choices[:program_ids])
      end
      if recording
        if scope == :surface && params[:construct_release].present?
          construct_reviewed_release!(assessment, recording, plan:, identity:)
        end
        unless recording.verified_release_membership?
          raise CanonicalCatalog::Store::Unverified, "Verify and admit a release containing this recording before resolving these observations."
        end

        if scope == :surface && assessment && params[:recording_mbid].present?
          RecordingResolution::SongRecognition.new(assessment, params[:recording_mbid])
            .apply!(listener: current_user, recording:, choice: params[:song_association].to_s.presence)
        end
        if assessment && scope == :surface
          aliases = assessment.evidence.fetch("credited_artist_aliases", {})
          recording.artists.each do |artist|
            rows = aliases[artist.mbid]
            rows ||= assessment.evidence.dig("manual_identifier", "artist_aliases") if manual && recording.artists.one?
            next unless rows.present? && Clients::Musicbrainz::MBID.match?(artist.mbid.to_s)

            CanonicalCatalog::Names.retain_provider_aliases!(artist, rows, source_url: "https://musicbrainz.org/artist/#{artist.mbid}")
          end
        end
        unless recording.canonical_membership
          request = CatalogImport.request!(CatalogImport::RECORDING_METADATA, recording.id, context)
        end
      end
    end
    request&.dispatch
    notice = params[:pending_release_review].present? ? "Recording and release decisions saved." : "Recording decision saved."
    return_path = confirmed_resolution_return_path(target) if mode == "resolved"
    redirect_to(return_path || resolution_surface_path(target), notice:, status: :see_other)
  rescue ActiveRecord::StaleObjectError
    redirect_to resolution_surface_path(@observation), alert: "This assignment changed. Review the current decision and submit again.", status: :see_other
  rescue CanonicalCatalog::Store::Unverified => error
    redirect_to resolution_surface_path(@observation), alert: error.message.presence || "The selected evidence could not be verified.", status: :see_other
  rescue ArgumentError
    redirect_to resolution_surface_path(@observation), alert: "Check the candidate and scope. Optional comments are limited to 500 characters.", status: :see_other
  end

  def review_song
    surface = @workspace.surface(@observation)
    assessment = @workspace.assessments(surface).find(params[:assessment_id])
    raise ArgumentError unless assessment_matches_claims?(assessment, @observation)

    review = RecordingResolution::SongReview.new(assessment, RecordingResolution::Ranking.call(surface, assessment.evidence, source_hints: true))
    raise ArgumentError unless review.available?

    ActiveRecord::Base.transaction do
      current_user.lock!
      current_user.managed_archive_grants.lock.find_by!(lastfm_account_id: @observation.lastfm_account_id)
      if params[:operation] == "song_only"
        song = review.songs.fetch(Integer(params[:song_id], 10))
        RecordingResolution::Ledger.record!(listener: current_user, scrobble: @observation,
          scope: { nil => :surface, "scrobble" => :scrobble }.fetch(params[:scope]), song:,
          mode: "song_only", assessment:, reason: "Song confirmed; recording unspecified",
          expected_head: params[:head].presence&.then { |value| Integer(value, 10) })
      elsif params[:operation] == "admit_recording"
        admit_song_recording!(assessment, review)
      else
        review_song_catalog!(review, assessment, surface)
      end
    end

    if params[:operation] == "song_only"
      return_path = confirmed_resolution_return_path(@observation, return_to_plays: params[:scope] != "scrobble")
    end
    redirect_to return_path || resolution_surface_path(@observation, section: "evidence"), notice: "Song decision saved.", status: :see_other
  rescue ArgumentError, KeyError, ActiveRecord::StaleObjectError, ActiveRecord::RecordInvalid, CanonicalCatalog::Store::Unverified
    redirect_to resolution_surface_path(@observation, section: "evidence"),
      alert: "Review the available Song evidence and current selections, then try again.", status: :see_other
  end

  def defer
    comment = params[:comment].to_s.strip.presence
    raise ArgumentError if comment.to_s.length > 500

    feedback = (params[:feedback].presence || "deferred").presence_in(%w[deferred rejected]) || raise(ArgumentError)
    candidate_mbid = params[:recording_mbid].presence
    raise ArgumentError if feedback == "rejected" && candidate_mbid.nil?

    target = params[:play_id].present? ? @workspace.matching(@observation).find(params[:play_id]) : @observation
    scope = params[:play_id].present? ? :scrobble : :surface
    ActiveRecord::Base.transaction do
      current_user.lock!
      current_user.managed_archive_grants.lock.find_by!(lastfm_account_id: target.lastfm_account_id)
      surface = RecordingResolution::Ledger.attach!(target)
      head = @workspace.history(surface).where(user_id: current_user.id, scrobble_id: scope == :scrobble ? target.id : nil).first
      expected = params[:head].presence&.then { |value| Integer(value) }
      raise ActiveRecord::StaleObjectError.new(head || surface, "defer") unless head&.id == expected

      assessment = @workspace.assessments(surface).find(params[:assessment_id]) if params[:assessment_id].present?
      ranking = decision_ranking(assessment, surface, target)
      raise ArgumentError if assessment && !assessment_matches_claims?(assessment, target)
      raise ArgumentError if candidate_mbid && !Array(ranking).any? { |row| row["recording_mbid"] == candidate_mbid }
      code = feedback == "rejected" ? "rejected_candidate" : "deferred_review"
      snapshot = RecordingResolution::ReviewSnapshot.capture(assessment:, ranking: ranking || [], feedback:,
        candidate_mbid:, affected_count: 0)

      RecordingResolution::Ledger.record!(listener: current_user, scrobble: target, scope:,
        mode: head&.mode || "inherit", reason: feedback == "rejected" ? "Rejected candidate" : "Deferred review", recording: Recording.find_by(id: head&.recording_id),
        assessment: RecordingResolution::Assessment.find_by(id: head&.assessment_id), expected_head: expected,
        metadata: { "reason_code" => code, "comment" => comment, "previous_decision_id" => head&.id,
          "affected_scope" => scope.to_s, "review_snapshot" => snapshot }.compact)
    end
    redirect_to resolution_surface_path(@observation, play: params[:play_id].presence), notice: feedback == "rejected" ? "Candidate rejected." : "Review deferred.", status: :see_other
  rescue ArgumentError, ActiveRecord::StaleObjectError
    redirect_to resolution_surface_path(@observation), alert: "This assignment changed. Review the current decision and submit again.", status: :see_other
  end

  def retain_configuration
    assessment = @workspace.assessments(@workspace.surface(@observation)).find(params[:assessment_id])
    raise ActiveRecord::RecordNotFound unless assessment_matches_claims?(assessment, @observation)

    release, edition = configurations_for(assessment).find do |_, data|
      data["id"] == params[:edition_mbid]
    end || raise(ActiveRecord::RecordNotFound)
    release.with_lock do
      ReleaseConfiguration.retain!(release, edition, provenance: {
        "assessment_id" => assessment.id, "assessment_digest" => assessment.digest
      })
    end
    redirect_to release_path(release), notice: "Verified source configuration retained.", status: :see_other
  rescue CanonicalCatalog::Store::Unverified => error
    redirect_to resolution_surface_path(@observation, section: "evidence"), alert: error.message, status: :see_other
  end

  def select_reviewed_configuration
    assessment = @workspace.assessments(@workspace.surface(@observation)).find(params[:assessment_id])
    raise ActiveRecord::RecordNotFound unless assessment_matches_claims?(assessment, @observation)

    review = RecordingResolution::ReleaseReview.new(assessment.evidence)
    raise ActiveRecord::RecordNotFound unless review.policy

    edition = review.configurations.find { |item| item.data["id"] == params[:edition_mbid] }
    raise ActiveRecord::RecordNotFound unless edition

    release = current_user.with_lock do
      RecordingSourceDecision.lock!
      records = Release.where(release_group_mbid: review.group).limit(2).to_a
      raise CanonicalCatalog::Store::Unverified, "Review conflicting catalog releases first." if records.many?

      parent = records.first
      if parent.nil? && params[:admit] == "1"
        request = CatalogImport.create!(kind: "reviewed_configuration_admission", state: "imported",
          entity_id: assessment.id, due_at: Time.current, context: { reviewer_id: current_user.id, assessment_id: assessment.id })
        evidence = Struct.new(:provenance).new(Array(assessment.evidence["requests"]))
        parent = CanonicalCatalog::Store.new(request, evidence).release(edition.data, edition.slots, strict_collection: true)
      end
      raise CanonicalCatalog::Store::Unverified, "Admit an album configuration before choosing a preference." unless parent

      snapshot = ReleaseConfiguration.retain!(parent, edition.data,
        provenance: { "assessment_id" => assessment.id, "assessment_digest" => assessment.digest })
      ReleaseConfigurationDecision.select!(current_user, parent, snapshot)
      parent
    end
    redirect_to release_path(release), notice: "Release configuration selected.", status: :see_other
  rescue CanonicalCatalog::Store::Unverified => error
    redirect_to resolution_surface_path(@observation), alert: error.message, status: :see_other
  end

  def admit_adjacent_release
    assessments = @workspace.assessments(@workspace.surface(@observation))
    assessment = assessments.find(params[:assessment_id])
    raise ActiveRecord::RecordNotFound unless assessment_matches_claims?(assessment, @observation)

    release = Release.transaction do
      RecordingSourceDecision.lock!
      latest = assessments.where(group_id: assessment.group_id).reorder(id: :desc).first
      raise CanonicalCatalog::Store::Unverified, "Investigation changed. Review the latest evidence." if latest != assessment

      source, edition = adjacent_programs_for(assessment).find do |mbid, data|
        mbid == params[:recording_mbid] && data["id"] == params[:edition_mbid]
      end || raise(ActiveRecord::RecordNotFound)
      verified = CanonicalCatalog::Edition.new(edition, edition.fetch("id"), recording_mbid: source)
      history = assessment.evidence.fetch("additional_recording_publications", {}).fetch(source, assessment.evidence)
      review = CatalogImport.create!(kind: "adjacent_release_admission", state: "imported", entity_id: assessment.id,
        due_at: Time.current, context: { reviewer_id: current_user.id, assessment_id: assessment.id,
          assessment_digest: assessment.digest, source_recording_mbid: source, edition_mbid: edition.fetch("id") })
      provenance = Struct.new(:provenance).new(Array(history["requests"]))
      CanonicalCatalog::Store.new(review, provenance).release(edition, verified.slots, strict_collection: true)
    end
    redirect_to release_path(release), notice: "Adjacent release admitted.", status: :see_other
  rescue CanonicalCatalog::Store::Unverified => error
    redirect_to resolution_surface_path(@observation, section: "evidence"), alert: error.message, status: :see_other
  end

  def release_batch
    @batch = build_release_batch
    @proposals = @batch.proposals
    @batch_token = @batch.token(@proposals) if @proposals.any?
  rescue ArgumentError
    redirect_to resolution_surface_path(@observation), alert: "A verified complete release tracklist is required.", status: :see_other
  end

  def confirm_release_batch
    batch = build_release_batch
    choices = params[:choices]
    raise ArgumentError unless choices.is_a?(ActionController::Parameters)

    choices = choices.to_unsafe_h
    saved = batch.confirm!(params[:batch_token], choices, comment: params[:comment].to_s.strip.presence)
    redirect_to(((plays_return_path(confirmed: true) || resolution_return_path) if saved.positive?) || resolution_surface_path(batch.anchor), notice: "Review saved. Confirmed #{view_context.pluralize(saved, 'observation')}.", status: :see_other)
  rescue ArgumentError, ActiveRecord::StaleObjectError
    redirect_to resolution_surface_path(@observation), alert: "Review changed or expired. Open a fresh batch.", status: :see_other
  end

  private

  def confirmed_resolution_return_path(observation, return_to_plays: true)
    RecordingResolution::Dashboard.new(current_user).retire_suggestion(observation)
    (plays_return_path(confirmed: true) if return_to_plays) || resolution_return_path
  end

  def resolution_distinct_recording_count_for(assessment)
    candidates = RecordingResolution::Workspace.candidates(assessment)
    view_context.resolution_distinct_recording_count(assessment, candidates)
  end

  def adjacent_programs_for(assessment)
    histories = assessment.evidence.fetch("additional_recording_publications", {})
    retained_groups = Array(assessment.evidence["construction_editions"]).filter_map { |data| data.dig("release-group", "id") }
    programs = histories.flat_map do |mbid, history|
      Array(history["adjacent_programs"]).filter_map do |edition|
        group = edition.dig("release-group", "id")
        next if retained_groups.include?(group) || history.dig("exact_recording", "id") != mbid
        next unless CanonicalCatalog::Edition.original_context?(edition) && !CanonicalCatalog::Edition.mispressing?(edition)
        next unless Array(history["releases"]).any? { |row| row["id"] == edition["id"] && row["slots"].present? }

        [ mbid, edition ]
      end
    end
    review = RecordingResolution::ReleaseReview.new(assessment.evidence)
    if review.policy
      programs += review.programs.map { |edition, matches| [ matches.first.fetch(:source_recording_mbid), edition.data ] }
    end
    known = Release.where(release_group_mbid: programs.map { |_, edition| edition.dig("release-group", "id") }).pluck(:release_group_mbid).to_set
    programs.reject { |_, edition| known.include?(edition.dig("release-group", "id")) }
      .uniq { |_, edition| edition.fetch("id") }
  end

  def configurations_for(assessment)
    editions = Array(assessment.evidence["construction_editions"])
    groups = editions.filter_map { |data| data.dig("release-group", "id") }.uniq
    releases = Release.where(release_group_mbid: groups).where.not(catalog_verified_at: nil).group_by(&:release_group_mbid)
    editions.filter_map do |data|
      matching = releases.fetch(data.dig("release-group", "id"), [])
      next unless matching.one? && data["status"] == "Official" && !CanonicalCatalog::Edition.mispressing?(data)

      CanonicalCatalog::Edition.new(data, CanonicalCatalog::Store.mbid!(data["id"]))
      [ matching.first, data ]
    rescue CanonicalCatalog::Store::Unverified
      nil
    end
  end

  def build_release_batch
    anchor = params[:play].present? ? @workspace.matching(@observation).find(params[:play]) : @observation
    RecordingResolution::ReleaseBatch.new(current_user, anchor, Release.find(params[:release_id]))
  end

  def decision_ranking(assessment, surface, target)
    return unless assessment

    if params[:listener_ranking_token].present?
      return RecordingResolution::ListenerReleaseReview.new(current_user, target, assessment).read(params[:listener_ranking_token])
    end

    RecordingResolution::Ranking.call(surface, assessment.evidence, source_hints: true)
  end

  def contribution_drafts
    MusicbrainzContributionDraft.where(user: current_user, scrobble: @observation)
  end

  def contribution_callback_verifier
    Rails.application.message_verifier(:musicbrainz_contribution_handoff)
  end

  def contribution_work(draft)
    CatalogImport.where(kind: RecordingResolution::Investigation::KIND)
      .where("context @> ?", { contribution_draft_id: draft.id, requester_id: current_user.id }.to_json)
      .order(id: :desc).first
  end

  def contribution_assessment(work)
    @workspace.assessments(@workspace.surface(@observation)).where(group_id: work.entity_id)
      .where("evidence->'contribution_review'->>'draft_id' = ?", work.context.fetch("contribution_draft_id").to_s)
      .where("evidence->'contribution_review'->>'edition_mbid' = ?", work.context.fetch("release_mbid"))
      .where("(evidence->'contribution_review'->>'work_id' = ? OR evidence->'contribution_review'->>'work_id' IS NULL)", work.id.to_s).first
  end

  def verify_contribution(draft, mbid, resolve_matching: false, retry_work: nil, approval: nil)
    work = RecordingResolution::Investigation.new(current_user, @observation).request(
      refresh: true, release_mbid: mbid, contribution_draft: draft, contribution_scope: ("surface" if resolve_matching),
      retry_contribution_id: retry_work&.id, approved_contribution_edition: approval)
    if work&.context&.values_at("contribution_draft_id", "release_mbid") == [ draft.id, mbid ]
      redirect_to contribution_resolution_surface_path(@observation, draft: draft.id), notice: "MusicBrainz verification requested.", status: :see_other
    else
      redirect_to contribution_resolution_surface_path(@observation, draft: draft.id, release_mbid: mbid),
        alert: "Verification is unavailable or another investigation is running. You can try again here.", status: :see_other
    end
  end
  def set_contribution_context
    @contribution_track = @observation.payload["track_name"]
    @contribution_artist = @observation.payload["artist_name"]
    assessment = @workspace.assessments(@workspace.surface(@observation)).first
    @existing_contribution_candidates = RecordingResolution::Workspace.candidates(assessment).first(8)
    artist_ids = Artist.where(name: @contribution_artist).where.not(mbid: nil).distinct.limit(2).pluck(:mbid)
    @fields["artist_mbid"] = artist_ids.first if !@draft && artist_ids.one? && @fields["artist"] == @contribution_artist &&
      @fields["artist_mbid"].blank?
    @editor_seed = Musicbrainz::ReleaseSeed.new(@fields) if @draft
  end

  def independent_publication_fields
    fields = params.fetch(:publication, ActionController::Parameters.new).permit(
      :title, :date, :type, :source_url, :credits, :tracks, :track_count, :release_id,
      artists: [ :name, :url, :join_phrase, :artist_id ], program: [ :title, :duration, :url, :recording_id, :song_id, :song_url ]
    ).to_h
    %w[artists program].each do |key|
      fields[key] = fields[key].values if fields[key].is_a?(Hash)
    end
    fields
  end

  def publication_rows(value, keys)
    value.lines.reject(&:blank?).map { |line| keys.zip(line.strip.split("|", 3).map(&:strip)).to_h }
  end

  def publication_suggestions
    context = publication_preparation_context
    prior = @workspace.assessments(@workspace.surface(@observation)).first
    verified = prior&.evidence&.fetch("verified_recording", nil)
    effective_id = RecordingResolution::Ledger.effective(current_user).find(@observation.id).effective_recording_id
    recording = Recording.find_by(id: effective_id) if effective_id
    if !recording && verified
      ids = CanonicalCatalog::ExternalIdentity.musicbrainz_targets("recording", [ verified["id"] ])
      recording = Recording.find_by(id: ids[verified["id"]])&.effective_recording
    end

    track = { "title" => context[:track] }
    artists = [ { "name" => context[:artist] } ]
    title = RecordingResolution::DiscoveryTitle
    if recording && title.match?(recording.title, context[:track])
      track["title"] = recording.title
      track["recording_id"] = recording.id
      track["duration"] = publication_duration(recording.duration_ms)
      track["url"] = publication_identity_url(recording)
      credits = recording.recording_artists.order(:position).includes(:artist)
      if credits.any?
        artists = credits.map do |credit|
          { "name" => credit.artist.name, "artist_id" => credit.artist_id, "url" => publication_identity_url(credit.artist) }
        end
      end
    elsif verified && title.match?(verified["title"], context[:track])
      credits = Array(verified["artist-credit"])
      caption = credits.map { |credit| credit["name"].to_s + credit["joinphrase"].to_s }.join
      if title.match?(caption, context[:artist])
        track["duration"] = publication_duration(verified["length"])
        track["url"] = Array(verified["spotify_identity_urls"]).sole if Array(verified["spotify_identity_urls"]).one?
        artists = credits.map do |credit|
          urls = Array(credit.dig("artist", "spotify_identity_urls"))
          { "name" => credit["name"], "url" => (urls.first if urls.one?), "join_phrase" => credit["joinphrase"] }
        end
      end
    end
    { "title" => context[:album].presence || context[:track], "artists" => artists, "program" => [ track ] }
  end

  def publication_duration(milliseconds)
    return unless milliseconds.is_a?(Integer) && milliseconds.positive?

    minutes, remainder = milliseconds.divmod(60_000)
    seconds, fraction = remainder.divmod(1_000)
    format("%d:%02d", minutes, seconds) + (fraction.zero? ? "" : format(".%03d", fraction))
  end

  def publication_identity_url(entry)
    kind = CatalogExternalIdentity::TARGETS.key(entry.class)
    associated_url = CatalogExternalIdentity.where(kind => entry).order(:id).filter_map do |identity|
      identity.evidence["source_url"].presence
    end.first
    associated_url || ("https://musicbrainz.org/#{kind}/#{entry.mbid}" if Clients::Musicbrainz::MBID.match?(entry.mbid.to_s))
  end

  def publication_preparation_context
    artist, album, track = @observation.payload.values_at("artist_name", "album_name", "track_name")
    { artist:, album:, track: }
  end

  def independent_publication_verifier
    Rails.application.message_verifier(:independent_publication_review)
  end

  def authorize_management
    head :forbidden unless current_user.managed_archive_grants.exists?(lastfm_account_id: @observation.lastfm_account_id)
  end

  def workspace
    @workspace = RecordingResolution::Workspace.new(current_user)
  end

  def observation
    @observation = @workspace.observations.find(params[:id])
  end

  def affected_count(target, surface, scope)
    return 1 if scope == :scrobble

    @workspace.matching(target).where.not(id: protected_plays(surface).select(:scrobble_id)).count
  end

  def admit_song_recording!(assessment, review)
    mbid = params[:recording_mbid].to_s
    raise ArgumentError unless review.candidate_ids.include?(mbid)

    RecordingSourceDecision.lock!
    plan = CanonicalCatalog::ResolutionPlan.new(assessment, mbid, 0)
    proposal = plan.proposals.find { |item| plan.edition_id(item) == params[:edition] }
    unless proposal && proposal.existing.nil? &&
        ActiveSupport::SecurityUtils.secure_compare(plan.fingerprint, params[:plan].to_s)
      raise ActiveRecord::StaleObjectError.new(assessment, "admit recording for Song review")
    end

    recording = plan.identity.apply!(assessment, current_user)
    request = CatalogImport.create!(kind: "release_construction", entity_id: recording.id, due_at: Time.current,
      state: "imported", context: { "assessment_id" => assessment.id, "reviewer_id" => current_user.id })
    CanonicalCatalog::ReviewedConstruction.apply!(proposal, request, assessment)
    raise CanonicalCatalog::Store::Unverified unless recording.verified_release_membership?
  end

  def review_song_catalog!(review, assessment, surface)
    reason = params[:reason].to_s.strip
    raise ArgumentError if reason.blank? || reason.length > 500

    if params[:operation] == "publication"
      song = review.songs.fetch(Integer(params[:song_id], 10))
      song.publications.create!(user: current_user, resolution_assessment: assessment,
        title: params[:publication_title], date: params[:publication_date], url: params[:publication_url], reason:)
      return
    end

    operation = params[:operation].presence_in(%w[associate detach]) || raise(ArgumentError)
    ids = Array(params[:recording_ids]).map { |value| Integer(value, 10) }.uniq
    recordings = review.recordings.select { |recording| ids.include?(recording.id) }
    raise ArgumentError unless ids.any? && recordings.size == ids.size

    song = if operation == "associate"
      if params[:song_id].present?
        review.songs.fetch(Integer(params[:song_id], 10))
      else
        Song.create!(title: params[:song_title].to_s.strip.presence || surface.track, artist_credit: surface.artist)
      end
    end

    recordings.each do |recording|
      expected_head = params.dig(:association_heads, recording.id.to_s).presence&.then { |value| Integer(value, 10) }
      SongRecordingDecision.record!(listener: current_user, recording:, song:, assessment:, reason:, expected_head:,
        evidence: { "source_recording_mbid" => recording.mbid, "shared_work_leads" => review.shared_work,
          "recording" => RecordingResolution::SongReview.source(assessment, recording.mbid).slice("disambiguation", "relationships") })
    end
  end

  def protected_plays(surface)
    @workspace.history(surface).where(user_id: current_user.id).where.not(scrobble_id: nil)
      .where.not(mode: "inherit").where("NOT EXISTS (SELECT 1 FROM resolution_decisions successor WHERE successor.predecessor_id = resolution_decisions.id)")
      .reorder(nil)
  end

  def assessment_matches_claims?(assessment, target)
    RecordingResolution::Group.find(assessment.group_id).claims ==
      target.payload.slice(*RecordingResolution::PilotRunner::CLAIM_FIELDS)
  end

  def construct_reviewed_release!(assessment, recording, plan:, identity:)
    recording.lock!
    choices = plan&.proposals || CanonicalCatalog::ReviewedConstruction.resolution_choices(
      assessment, params[:recording_mbid], recording, source_ids: identity&.source_ids || [ params[:recording_mbid] ]).flatten
    proposal = choices.find { |item| item.construction.base.data["id"] == params[:construct_release] }
    if proposal.nil?
      # A previously rendered form may still submit the release group.
      compatible = choices.select { |item| item.construction.base.data.dig("release-group", "id") == params[:construct_release] }
      proposal = compatible.first if compatible.one?
    end
    raise ActiveRecord::StaleObjectError.new(recording, "construct release") unless proposal

    existing = proposal.existing
    if existing
      existing.lock!
      expected_head = params[:construction_heads]&.[](proposal.construction.base.data["id"]) || params[:construction_head]
      unless CanonicalCatalog::ReviewedConstruction.head(existing) == expected_head
        raise ActiveRecord::StaleObjectError.new(existing, "correct release")
      end
    end
    publication = CanonicalCatalog::ReviewedPublication.new(proposal.construction, assessment.evidence)
    selected = params[:publication_recordings].present? || params[:related_publication].present?
    needs_review = CanonicalCatalog::ReviewedConstruction.needs_review?(proposal, recording)
    return unless needs_review || selected

    review = CatalogImport.create!(kind: "release_construction", entity_id: recording.id, due_at: Time.current,
      state: "imported", context: { "assessment_id" => assessment.id, "reviewer_id" => current_user.id })
    parent = needs_review ? CanonicalCatalog::ReviewedConstruction.apply!(proposal, review, assessment, corrected_release: existing) : existing
    if selected
      publication.apply!(parent, review, assessment, current_user,
        addition_ids: params[:publication_recordings] || [], related_id: params[:related_publication])
    end
  end

  def selection(assessment, target, identity:)
    candidate = RecordingResolution::Workspace.candidate_evidence(assessment.evidence.except("verified_recording"))
      .find { |item| item["id"] == params[:recording_mbid] }
    raise ArgumentError unless candidate
    if RecordingResolution::Ranking.call(@workspace.surface(target), assessment.evidence, source_hints: true)
        .none? { |entry| entry["recording_mbid"] == candidate["id"] }
      raise ArgumentError
    end

    context = { "assessment_id" => assessment.id, "source_recording_mbid" => candidate.fetch("id") }
    record = identity ? identity.apply!(assessment, current_user) : CanonicalCatalog::Store.recording!(candidate)
    [ record, context ]
  end
end
