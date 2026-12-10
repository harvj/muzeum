class CanonicalLibraryController < ApplicationController
  MODELS = { "artists" => Artist, "releases" => Release, "recordings" => Recording }.freeze
  PAGE = 30
  include PublishedProfile
  skip_before_action :require_authentication,
    if: -> { public_profile_request? && %w[index show].include?(action_name) }
  before_action :section

  def index
    @query = params[:q].to_s.strip.first(100)
    records = catalog_scope
    if @model == Recording
      records = records.where.not(id: EffectiveRecordingMembership.where.not("recording_id = survivor_id").select(:recording_id))
    end
    field = @model == Artist ? "name" : "title"
    if @query.present?
      pattern = "%#{@model.sanitize_sql_like(@query)}%"
      matches = records.where("#{field} ILIKE ?", pattern)
      matches = matches.or(records.where(id: CanonicalCatalog::Names.search_ids(@model, pattern)))
      unless @model == Artist
        credit = @model == Recording ? RecordingArtist : ReleaseArtist
        matching_artists = Artist.where("name ILIKE ?", pattern)
          .or(Artist.where(id: CanonicalCatalog::Names.search_ids(Artist, pattern))).select(:id)
        matches = matches.or(records.where(id: credit.where(artist_id: matching_artists).select(@model.name.foreign_key)))
      end
      records = matches
    end
    if @model == Release
      @release_selection = ReleaseConfigurationSelection.new(listening_user, records.select(:id))
      @release_month = EffectiveReleaseDate.new(params[:release_month])
      if @release_month.iso&.length == 7
        ids = @release_selection.released_within(records, from: @release_month.first_day, through: @release_month.last_day).map(&:id)
        records = records.where(id: ids)
      end
    end
    cursor = params[:before].to_i
    @entries = if @model == Recording
      records = records.where("id < ?", cursor) if cursor.positive?
      with_artist_credits(records.order(id: :desc)).limit(PAGE + 1).to_a
    else
      listening_index_page(records, field, cursor)
    end
    @next_page = @entries.pop && @entries.last.id if @entries.size > PAGE
    @musical_identities, @inherited_musical_identities = MusicalIdentityDecision.presentation_for(@entries, listener: (current_user unless @public_profile))
  end

  def show
    @entry = with_artist_credits(catalog_scope).find(params[:id])
    if @entry.is_a?(Recording)
      @effective_recording = @entry.effective_recording
    end
    @archive_available = true
    unless @public_profile
      @may_import = current_user.managed_archive_grants.exists?
      @import_request = CatalogImport.latest(@section.singularize, @entry.id)
      @revision = CatalogRevision.where(entity_type: @model.name, entity_id: @entry.id).order(id: :desc).first
    end

    @history_window = CatalogListening::Window.new(period: params[:range], grouping: params[:grouping], start: params[:start])

    case @entry
    when Artist
      @geography = CatalogRevision.where(entity_type: CanonicalCatalog::ArtistGeography::ENTITY_TYPE, entity_id: @entry.id)
        .order(id: :desc).first
      load_artist_listening
    when Release
      @release_selection = ReleaseConfigurationSelection.new(listening_user, [ @entry.id ])
      @preferred_configuration = @release_selection.configuration(@entry)
      @configurations = @entry.release_configurations.order(:source_date, :edition_mbid, id: :desc).to_a
      @configuration_tracks = @preferred_configuration&.admitted_tracks
      base_slots = @entry.catalog_track_slots.base_sequence
      slots = base_slots.order(:medium, :position)
      cursor = slots.find_by(id: params[:after_track]) if params[:after_track].present?
      if cursor
        @track_offset = slots.where("(medium, position) <= (?, ?)", cursor.medium, cursor.position).count
        slots = slots.where("(medium, position) > (?, ?)", cursor.medium, cursor.position)
      end
      @slots = slots.includes(recording: :latest_description_decision).limit(101).to_a
      @additional_appearances = @entry.catalog_track_slots.additional_appearances.where.not(recording_id: base_slots.select(:recording_id))
        .order(:appearance_date, :edition_mbid, :medium, :position).includes(recording: :latest_description_decision).limit(200)
      @additional_edition_evidence = additional_edition_evidence
      @next_track = @slots.pop && @slots.last.id if @slots.size > 100
      if @may_import
        @original_release_targets = original_release_targets(@entry, @additional_appearances.map(&:recording_id).uniq)
      end
      @counted_tracks = ReleaseTrackListeningDecision.included_memberships(listening_user, [ @entry.id ])
        .pluck(:recording_id).to_set
      base_recording_ids = base_slots.distinct.pluck(:recording_id)
      @displayed_track_ids = @configuration_tracks ? @configuration_tracks.filter_map(&:recording_id).to_set : base_recording_ids.to_set
      @sibling_tracks = CatalogTrackSlot.where(release_id: catalog_scope.where(parent_release_id: @entry.id))
        .includes(:release, :recording).order(:release_id, :medium, :position).to_a.group_by(&:release)
      scaled_track_ids = @displayed_track_ids | (@counted_tracks - base_recording_ids)
      track_recording_ids = scaled_track_ids.to_a | @additional_appearances.map(&:recording_id) |
        @sibling_tracks.values.flatten.map(&:recording_id)
      @track_counts = recording_plays(track_recording_ids)
        .group("effective_resolution.recording_id").count(:id)
      projected_ids = EffectiveRecordingMembership.ids_for(track_recording_ids)
      track_recording_ids.zip(projected_ids).each { |original, effective| @track_counts[original] = @track_counts[effective] if @track_counts.key?(effective) }
      @release_track_max = @track_counts.values_at(*scaled_track_ids).compact.max.to_i
      other_ids = Array(params[:with_release]).first(PAGE).map { |id| Integer(id, exception: false) }.compact
      @activity_releases = catalog_scope.where(id: [ @entry.id, *other_ids ]).order(:id).to_a
      memberships = ReleaseConfigurationSelection.new(listening_user, @activity_releases.map(&:id)).memberships
      member_ids = memberships.map(&:last).uniq
      release_plays = recording_plays(member_ids)
      listening = CatalogListening.new(release_plays)
      @listening_total = listening.total
      @observation_count = @listening_total.plays
      unless @public_profile
        has_plays = if @activity_releases.one?
          @observation_count.positive?
        else
          recording_plays(memberships.select { |release_id, _| release_id == @entry.id }.map(&:last)).exists?
        end
        @ranked_release = ReleaseRanking.new(current_user, [ @entry ]).include?(@entry, has_plays:)
      end
      @timeline = listening.timeline(@history_window) if @archive_available
      @plays = ListeningPage.chronological(release_plays, before: params[:before_play]).limit(PAGE + 1).to_a
      @next_release_play = @plays.pop && @plays.last.id if @plays.size > PAGE
      @activity_recordings = Recording.where(id: @plays.map(&:effective_recording_id)).index_by(&:id)
      unless @public_profile
        @short_track_review = ShortTrackInference.new(current_user, @entry, @preferred_configuration)
        @short_track_proposals = @short_track_review.proposals(@plays)
        @short_track_history = @short_track_review.history.includes(:recording).order(id: :desc).limit(30).to_a
      end
    when Recording
      @chronology = CanonicalCatalog::RecordingChronology.latest(@entry)
      chronology_revisions = CatalogRevision.where(entity_type: "Recording", entity_id: @entry.id).order(id: :desc)
      @provider_recording_dates = chronology_revisions.where("evidence ? 'provider_recording_dates'")
        .pick(Arel.sql("evidence->'provider_recording_dates'")) || []
      @verified_first_release = chronology_revisions.where("evidence ? 'verified_publication'")
        .pick(Arel.sql("evidence->'verified_publication'->>'date'"))
      @first_release_claim = chronology_revisions
        .where("evidence->'musicbrainz' ? 'first-release-date'")
        .pick(Arel.sql("evidence->'musicbrainz'->>'first-release-date'"))
      member_ids = EffectiveRecordingMembership.members_of(@entry)
      @releases = if member_ids.one?
        @entry.admitted_releases
      else
        Release.where(id: CatalogTrackSlot.where(recording_id: member_ids).select(:release_id)).where.not(catalog_verified_at: nil)
      end
      @releases = @releases.order(:title, :id).includes(release_artists: :artist)
      @releases = @releases.merge(@profile_catalog.releases) if @public_profile
      cursor = @releases.find_by(id: params[:after_appearance]) if params[:after_appearance].present?
      if cursor
        @releases = @releases.where("(releases.title, releases.id) > (?, ?)", cursor.title, cursor.id)
      end
      @releases = @releases.limit(PAGE + 1).to_a
      @next_appearance = @releases.pop && @releases.last.id if @releases.size > PAGE
      plays = recording_plays([ @entry.id ])
      listening = CatalogListening.new(plays)
      @listening_total = listening.total
      @timeline = listening.timeline(@history_window) if @archive_available
      @observation_count = @listening_total.plays
      @plays = ListeningPage.chronological(plays, before: params[:before]).limit(PAGE + 1).to_a
      @next_page = @plays.pop && @plays.last.id if @plays.size > PAGE
    end
    related = [ *@recording_rows&.map(&:first), *@release_rows&.map(&:first), *@unranked_releases, *@slots&.map(&:recording), *@additional_appearances&.map(&:recording), *@releases ]
    @musical_identities, @inherited_musical_identities = MusicalIdentityDecision.presentation_for([ @entry, *related ], listener: (current_user unless @public_profile))
    @may_edit_identity = !@public_profile && verified_identity?(@entry)
    if @may_edit_identity
      identity_key = [ @entry.class.name, @entry.id ]
      @personal_identity = MusicalIdentityDecision.personal_for([ @entry ], current_user)[identity_key]
      @may_edit_global_identity = current_user.catalog_color_curator?
      if @entry.is_a?(Artist) || @may_edit_global_identity
        @global_identity = MusicalIdentityDecision.latest_for([ @entry ])[identity_key]
      end
      if @entry.is_a?(Artist) && !@global_identity&.colors&.present?
        @provisional_identity = MusicalIdentity::Provisional.assignments([ @entry ])[identity_key]
      end
    end
  end

  def configuration
    release = catalog_scope.find(params[:id])
    snapshot = release.release_configurations.find(params[:configuration_id]) if params[:configuration_id].present?
    ReleaseConfigurationDecision.select!(current_user, release, snapshot)
    redirect_to release_path(release), status: :see_other
  end

  def short_track_inference
    release = catalog_scope.find(params[:id])
    configuration = ReleaseConfigurationSelection.new(current_user, [ release.id ]).configuration(release)
    input = params.expect(inference: [ :before_id, :after_id, :recording_id, :evidence_digest, :decision ])
    ShortTrackInference.new(current_user, release, configuration).record!(**input.to_h.symbolize_keys)
    redirect_to release_path(release, anchor: "short-track-inference"), notice: "Inference review saved.", status: :see_other
  rescue ArgumentError => error
    redirect_to release_path(release, anchor: "short-track-inference"), alert: error.message.presence || "Invalid inference review.", status: :see_other
  end

  def ranking
    release = catalog_scope.find(params[:id])
    included = { "include" => true, "exclude" => false }.fetch(params[:decision]) { return head :unprocessable_entity }

    current_user.with_lock do
      latest = ReleaseRankingDecision.latest_for(current_user, [ release.id ])[release.id]
      ReleaseRankingDecision.create!(user: current_user, release:, included:) unless latest&.included == included
    end
    redirect_to release_path(release, details: "1", anchor: "entity-details"), status: :see_other
  end

  def track_listening
    release = Release.find(params[:id])
    return head :unprocessable_entity if release.parent_release_id

    included = { "include" => true, "exclude" => false }.fetch(params[:decision]) { return head :unprocessable_entity }

    updated_recording = current_user.with_lock do
      RecordingSourceDecision.lock!
      release.lock!
      recording = release.catalog_track_slots.additional_appearances.find_by!(recording_id: params[:recording_id]).recording

      raise ActiveRecord::RecordNotFound if release.catalog_track_slots.base_sequence.exists?(recording:)

      decisions = ReleaseTrackListeningDecision.where(user: current_user, release:, recording:)
      decisions.create!(included:) unless decisions.order(id: :desc).first&.included == included
      recording
    end
    redirect_to release_path(release, anchor: "edition-track-#{updated_recording.id}"), status: :see_other
  rescue CanonicalCatalog::Store::Unverified
    redirect_to release_path(release), alert: "Edition evidence changed. Review the release before including the track.", status: :see_other
  end

  def investigate_release_history
    return head :forbidden unless current_user.managed_archive_grants.exists?
    return head :service_unavailable unless CatalogImport.worker_enabled?

    release = catalog_scope.find(params[:id])
    work = nil
    created = false
    release.with_lock do
      tracklist = RecordingResolution::ReleaseTracklist.new(release)
      previous = CatalogImport.latest(CanonicalCatalog::ReleaseHistory::KIND, release.id)
      if previous&.active? || (previous&.state == "imported" && CanonicalCatalog::ReleaseHistory.latest(tracklist)&.catalog_import_id == previous.id)
        work = previous
      else
        work = CatalogImport.request!(CanonicalCatalog::ReleaseHistory::KIND, release.id,
          { reference_revision_id: tracklist.revision.id, reviewer_id: current_user.id })
        created = true
      end
    end
    work.dispatch if created
    redirect_to release_edition_evidence_path(release), notice: "Release history investigation requested.", status: :see_other
  rescue ArgumentError
    redirect_to release_path(release), alert: "Release history requires a verified reference tracklist.", status: :see_other
  end

  def edition_evidence
    @entry = catalog_scope.find(params[:id])
    @may_import = current_user.managed_archive_grants.exists?
    @configurations = @entry.release_configurations.order(:source_date, :edition_mbid, id: :desc)
    @additional_edition_evidence = additional_edition_evidence
    @history_request = CatalogImport.latest(CanonicalCatalog::ReleaseHistory::KIND, @entry.id)
    @admitted_recordings = @entry.catalog_track_slots.includes(:recording).map(&:evidence_recording_mbid).to_set
    @history_rows = release_history_rows(@entry, @additional_edition_evidence)
  end

  def admit_edition_track
    return head :forbidden unless current_user.managed_archive_grants.exists?

    release = Release.find(params[:id])
    current_user.with_lock do
      RecordingSourceDecision.lock!
      release.lock!
      if params[:batch] == "1"
        admit_release_history_selection!(release)
      elsif params[:related_program].present?
        admit_related_history_program!(release)
      else
        admit_edition_recording!(release, params[:source_recording_mbid], params[:edition_mbid], params[:release_revision_id])
      end
    end
    if params[:batch] == "1"
      redirect_to release_path(release, anchor: "additional-recordings"), notice: "Selected recordings admitted.", status: :see_other
    elsif params[:related_program].present?
      redirect_to release_edition_evidence_path(release), notice: "Related release admitted.", status: :see_other
    else
      redirect_to release_path(release, anchor: "additional-recordings"), notice: "Additional recording admitted.", status: :see_other
    end
  rescue ArgumentError, CanonicalCatalog::Store::Unverified
    redirect_to release_path(release), alert: "Edition evidence changed. Review the source before admitting the recording.", status: :see_other
  end

  def reclassify_edition_track
    return head :forbidden unless current_user.managed_archive_grants.exists?

    release = catalog_scope.find(params[:id])
    target = catalog_scope.find(params[:original_release_id])
    Release.transaction do
      RecordingSourceDecision.lock!
      Release.where(id: [ release.id, target.id ]).order(:id).lock.load
      slots = release.catalog_track_slots.additional_appearances.where(recording_id: params[:recording_id])
      recording = slots.first!.recording
      destination = original_release_targets(release, [ recording.id ]).fetch(recording.id, []).find { |item| item == target }
      raise CanonicalCatalog::Store::Unverified unless destination
      raise CanonicalCatalog::Store::Unverified if release.catalog_track_slots.base_sequence.exists?(recording:)

      tracklist = RecordingResolution::ReleaseTracklist.new(destination)
      CatalogImport.create!(kind: "release_track_reclassification", state: "imported", entity_id: release.id, due_at: Time.current,
        context: { reviewer_id: current_user.id, recording_id: recording.id, removed_memberships: slots.as_json,
          original_release_id: destination.id, original_tracklist_revision_id: tracklist.revision.id })
      slots.destroy_all
    end
    redirect_to release_path(release), notice: "Additional membership reclassified under #{target.title}.", status: :see_other
  rescue ArgumentError, CanonicalCatalog::Store::Unverified
    redirect_to release_path(release), alert: "A verified original tracklist containing this recording is required.", status: :see_other
  end

  def verified_identity?(entry)
    return entry.catalog_verified_at.present? if entry.is_a?(Release)
    return true if Clients::Musicbrainz::MBID.match?(entry.mbid.to_s)

    return entry.verified_release_membership? if entry.is_a?(Recording)

    CatalogExternalIdentity.exists?(artist_id: entry.id) ||
      entry.releases.where.not(catalog_verified_at: nil).exists? ||
      entry.recordings.joins(:admitted_releases).where.not(releases: { catalog_verified_at: nil }).exists?
  end
  private :verified_identity?

  def musical_identity
    entry = catalog_scope.find(params[:id])
    return head :forbidden unless verified_identity?(entry)
    input = params.expect(musical_identity: [ :head, :global_head, :rationale, :inherit, :scope, :global, :provisional_head, colors: [] ])
    personal = input[:scope] == "personal" && input[:global].blank?
    return head :forbidden unless personal || current_user.catalog_color_curator?

    entry.with_lock do
      if input[:global].in?(%w[confirm reject])
        review_provisional_identity(entry, input)
        next
      end

      stream = personal ? MusicalIdentityDecision.personal_for([ entry ], current_user) : MusicalIdentityDecision.latest_for([ entry ])
      previous = stream[[ entry.class.name, entry.id ]]
      if !personal && entry.is_a?(Artist) && !previous&.colors&.present?
        proposal = MusicalIdentity::Provisional.assignments([ entry ])[[ "Artist", entry.id ]]
      end
      previous_head = personal || input[:global].blank? ? input[:head] : input[:global_head]
      changed_proposal = !personal && input[:provisional_head].present? &&
        proposal&.revision&.id.to_s != input[:provisional_head].to_s
      if previous&.id.to_s != previous_head.to_s || changed_proposal
        flash[:alert] = "Musical identity changed. Review the latest assignment before editing."
      else
        inherit = input[:inherit] == "1" || input[:global] == "clear"
        decision = MusicalIdentityDecision.new(entity: entry, user: current_user, personal:,
          colors: inherit ? [] : Array(input[:colors]).reject(&:blank?), rationale: inherit ? nil : input[:rationale])
        if decision.save
          if !personal && !inherit && decision.colors.present? && entry.is_a?(Artist) && !previous&.colors&.present?
            proposal = MusicalIdentity::Provisional.assignments([ entry ])[[ "Artist", entry.id ]]
            MusicalIdentity::Provisional.review!(entry, current_user, proposal, "replace", decision:) if proposal
          end
          flash[:notice] = "Musical identity saved."
        else
          flash[:alert] = decision.errors.full_messages.to_sentence
        end
      end
    end
    redirect_to helpers.catalog_entry_path(entry, anchor: "guide-assignment"), status: :see_other
  end

  def review_provisional_identity(entry, input)
    key = [ "Artist", entry.id ]
    deliberate = MusicalIdentityDecision.latest_for([ entry ])[key] if entry.is_a?(Artist)
    assignment = MusicalIdentity::Provisional.assignments([ entry ])[key] if entry.is_a?(Artist) && !deliberate&.colors&.present?
    unless assignment && assignment.revision.id.to_s == input[:provisional_head].to_s &&
        deliberate&.id.to_s == input[:global_head].to_s
      flash[:alert] = "Musical identity changed. Review the latest assignment before editing."
      return
    end

    action = input[:global]
    if action == "confirm"
      decision = MusicalIdentityDecision.create!(entity: entry, user: current_user, personal: false,
        colors: assignment.colors, rationale: "Confirmed MusicBrainz interpretation (revision #{assignment.revision.id}).")
    end
    MusicalIdentity::Provisional.review!(entry, current_user, assignment, action, decision:)
    flash[:notice] = action == "confirm" ? "Shared colors confirmed." : "Provisional colors rejected."
  end
  private :review_provisional_identity

  def retain_sides
    return head :forbidden unless current_user.catalog_color_curator?

    release = Release.where.not(catalog_verified_at: nil).find(params[:id])
    input = params.expect(side_layout: [ :edition_url, labels: {} ])
    NativeListening::SideLayout.retain_manual!(release, listener: current_user, edition_url: input[:edition_url], labels: input[:labels] || {})
    redirect_to release_path(release), notice: "Publication sides saved.", status: :see_other
  rescue ArgumentError => error
    redirect_to release_path(release), alert: error.message, status: :see_other
  end

  def investigate_sides
    return head :forbidden unless current_user.catalog_color_curator?

    release = Release.where.not(catalog_verified_at: nil).find(params[:id])
    work = CatalogImport.latest(NativeListening::SideLayout::KIND, release.id)
    unless work&.active? || work&.state == "imported"
      work = CatalogImport.request!(NativeListening::SideLayout::KIND, release.id)
    end
    work&.dispatch
    redirect_to release_path(release), notice: "Publication sides will be checked in the background.", status: :see_other
  end

  def chronology
    recording = Recording.find(params[:id])
    unless current_user.managed_archive_grants.exists? && Clients::Musicbrainz::MBID.match?(recording.mbid.to_s)
      return head :forbidden
    end

    input = params.expect(chronology: [ :start_date, :end_date, :source, :head ])
    CanonicalCatalog::RecordingChronology.record!(recording, current_user, **input.to_h.symbolize_keys)
    redirect_to recording_path(recording, anchor: "recording-chronology"), notice: "Recording date saved.", status: :see_other
  rescue ArgumentError, ActiveRecord::StaleObjectError => error
    redirect_to recording_path(recording, anchor: "recording-chronology"), alert: error.message, status: :see_other
  end

  def import
    return head :forbidden unless current_user.managed_archive_grants.exists?

    entry = @model.find(params[:id])
    mbid = entry.is_a?(Release) ? entry.ingested_from_release_mbid : entry.mbid
    return head :unprocessable_content unless Clients::Musicbrainz::MBID.match?(mbid.to_s)

    kind = @section.singularize
    request = CatalogImport.request!(kind, entry.id)
    request.dispatch
    redirect_to helpers.catalog_entry_path(entry, details: "1", anchor: "entity-details"), notice: "Import requested.", status: :see_other
  end

  private

  def original_release_targets(release, recording_ids)
    return {} if recording_ids.empty?

    slots = CatalogTrackSlot.base_sequence.where(recording_id: recording_ids).where.not(release_id: release.id)
      .includes(:release).to_a.group_by(&:release)
    targets = Hash.new { |hash, id| hash[id] = [] }
    slots.each do |target, tracks|
      verified = RecordingResolution::ReleaseTracklist.new(target)
      next unless verified.revision.evidence["original_context"] == true
      if release.parent_release_id
        earlier = EffectiveReleaseDate.for(target).last_day
        later = EffectiveReleaseDate.for(release).first_day
        next unless earlier && later && earlier < later
      end

      tracks.map(&:recording_id).uniq.each { |id| targets[id] << target }
    rescue ArgumentError
      next
    end
    targets
  end

  def release_history_rows(release, appearances)
    CanonicalCatalog::ReleaseHistory.review_rows(appearances, @release_history_revision&.evidence || {}, release.release_group_mbid)
  end

  def admit_release_history_selection!(release)
    appearances = additional_edition_evidence(release)
    selected = params[:selected]
    choices = params[:choice]
    raise CanonicalCatalog::Store::Unverified unless selected.is_a?(Array) && selected.present? && selected.all? { |id| id.is_a?(String) } &&
      choices.is_a?(ActionController::Parameters) && @edition_evidence_revision_id.to_s == params[:release_revision_id] &&
      @release_history_revision&.id.to_s == params[:history_revision_id].to_s

    # Reconstruct exact choices under lock, including already admitted options for safe replay.
    rows = release_history_rows(release, appearances).index_by { |row| row.fetch(:id) }
    selected.uniq.each do |id|
      index = Integer(choices[id].to_s, exception: false)
      raise CanonicalCatalog::Store::Unverified unless index && index >= 0

      option = rows[id]&.fetch(:options)&.[](index)
      raise CanonicalCatalog::Store::Unverified unless option

      source = option.fetch(:source)
      if (program = option.fetch(:program))
        admit_related_history_program!(release, source:, program_id: program.data.fetch("id"), confirmed: true)
      else
        admit_edition_recording!(release, source.fetch("recording_mbid"), source.fetch("edition_mbid"), params[:release_revision_id], confirmed: true)
      end
    end
  end

  def admit_related_history_program!(release, source: nil, program_id: params[:related_program], confirmed: params[:confirm_admission] == "1")
    appearances = additional_edition_evidence(release)
    selected = source || appearances.find { |row| row["recording_mbid"] == params[:source_recording_mbid] && row["edition_mbid"] == params[:edition_mbid] }
    raise CanonicalCatalog::Store::Unverified unless selected && @release_history_revision && confirmed &&
      @edition_evidence_revision_id.to_s == params[:release_revision_id] && @release_history_revision.id.to_s == params[:history_revision_id]

    programs = CanonicalCatalog::ReleaseHistory.programs(@release_history_revision.evidence, selected, release.release_group_mbid)
    program = programs.find { |edition| edition.data["id"] == program_id }
    raise CanonicalCatalog::Store::Unverified unless program
    return if Release.where(release_group_mbid: program.data.dig("release-group", "id")).where.not(catalog_verified_at: nil).exists?

    audit = CatalogImport.create!(kind: "release_history_program_admission", state: "imported", entity_id: release.id,
      due_at: Time.current, context: { reviewer_id: current_user.id, history_revision_id: @release_history_revision.id,
        source_recording_mbid: selected["recording_mbid"], edition_mbid: program.data["id"] })
    evidence = Struct.new(:provenance).new(Array(@release_history_revision.evidence["requests"]))
    CanonicalCatalog::Store.new(audit, evidence).release(program.data, program.slots, strict_collection: true)
  end

  def admit_edition_recording!(release, source_mbid, edition_mbid, revision_id, confirmed: params[:confirm_admission] == "1")
    appearances = additional_edition_evidence(release)
    selected = appearances.find { |track| track["recording_mbid"] == source_mbid && track["edition_mbid"] == edition_mbid && track["source_track"].present? }
    raise ActiveRecord::RecordNotFound unless selected

    verified_revision = RecordingResolution::ReleaseTracklist.new(release).revision
    raise CanonicalCatalog::Store::Unverified unless verified_revision.id.to_s == revision_id.to_s

    if @release_history_revision
      raise CanonicalCatalog::Store::Unverified unless confirmed &&
        params[:history_revision_id] == @release_history_revision.id.to_s &&
        CanonicalCatalog::ReleaseHistory.eligible_addition?(@release_history_revision.evidence, selected, release.release_group_mbid)
    end

    group = appearances.select { |track| track["comparison_group"] == selected["comparison_group"] }
    admitted = release.catalog_track_slots.additional_appearances.includes(:recording).find do |slot|
      group.any? { |track| track["recording_mbid"] == slot.evidence_recording_mbid }
    end
    return admitted.recording if admitted

    request = CatalogImport.create!(kind: "release_track_admission", state: "imported", entity_id: release.id,
      due_at: Time.current, context: { reviewer_id: current_user.id, release_revision_id: verified_revision.id,
        source_recording_mbid: source_mbid, edition_mbid: })
    provenance = Struct.new(:provenance).new(Array(verified_revision.evidence["requests"]) + Array(@release_history_revision&.evidence&.fetch("requests", nil)))
    slot = selected.fetch("source_track").symbolize_keys.merge(
      edition_mbid: selected.fetch("edition_mbid"), appearance_date: selected["edition_appearance_date"])
    CanonicalCatalog::ReleaseHistory.assert_distinct_additions!(release, [ slot ])
    track = CanonicalCatalog::Store.new(request, provenance).track_slot(release, slot)
    if release.catalog_track_slots.base_sequence.exists?(recording_id: track.recording_id) ||
        release.sibling_releases.joins(:catalog_track_slots).exists?(catalog_track_slots: { recording_id: track.recording_id })
      raise CanonicalCatalog::Store::Unverified
    end

    track.recording
  end

  def additional_edition_evidence(release = @entry)
    tracklist = RecordingResolution::ReleaseTracklist.new(release)
    @edition_evidence_revision_id = tracklist.revision.id
    @expanded_source_programs = Array(tracklist.revision.evidence["checked_recording_appearances"])
      .select { |edition| edition["expanded_program"].present? }
    @reference_track_count = tracklist.slots.size
    @reference_edition_date = tracklist.source_date
    @release_history_revision = CanonicalCatalog::ReleaseHistory.latest(tracklist)
    [ tracklist.revision, @release_history_revision ].compact.reverse.flat_map do |revision|
      CanonicalCatalog::ReleaseHistory.checked_appearances(revision.evidence)
    end.uniq { |track| track.values_at("recording_mbid", "edition_mbid", "medium", "position") }
  rescue ArgumentError
    []
  end

  def listening_index_page(records, field, cursor)
    pairs = if @model == Artist
      RecordingArtist.where(artist_id: records.select(:id)).distinct.pluck(:artist_id, :recording_id)
    else
      ReleaseConfigurationSelection.new(listening_user, records.select(:id)).memberships
    end
    pairs = EffectiveRecordingMembership.project_pairs(pairs) if @model == Artist
    by_recording = CatalogListening.new(recording_plays(pairs.map(&:last).uniq)).by_recording
    @index_listening = Hash.new(CatalogListening::EMPTY)
    pairs.each do |entity_id, recording_id|
      @index_listening[entity_id] += by_recording.fetch(recording_id, CatalogListening::EMPTY)
    end

    ordered = if @model == Release && params[:sort] == "release_date"
      @release_selection.newest_first(records).map(&:id)
    else
      records.pluck(:id, field).sort_by do |id, name|
        [ -@index_listening[id].milliseconds, name.downcase, id ]
      end.map(&:first)
    end
    @index_time_max = @index_listening[ordered.first].milliseconds
    offset = ordered.index(cursor)
    ids = ordered.slice(offset ? offset + 1 : 0, PAGE + 1)
    entries = with_artist_credits(records.where(id: ids)).index_by(&:id)
    ids.filter_map { |id| entries[id] }
  end

  def load_artist_listening
    recordings = Recording.where(id: @entry.recording_artists.select(:recording_id))
    recordings = recordings.merge(@profile_catalog.recordings) if @public_profile
    releases = Release.where(id: @entry.release_artists.select(:release_id)).or(
      Release.where(id: CatalogTrackSlot.where(recording_id: recordings.select(:id)).select(:release_id)))
    releases = releases.merge(@profile_catalog.releases) if @public_profile
    releases = releases.to_a
    ranking = ReleaseRanking.new(@public_profile&.owner || current_user, releases)
    @release_selection = ReleaseConfigurationSelection.new(listening_user, releases.map(&:id))
    memberships = @release_selection.memberships.group_by(&:first)
    records = Recording.where(id: EffectiveRecordingMembership.ids_for(recordings.ids)).includes(:artists, :canonical_membership, :latest_description_decision).to_a
    artist_listening = CatalogListening.new(recording_plays(records.map(&:id)))
    stats = artist_listening.by_recording
    @listening_total = stats.values.reduce(CatalogListening::EMPTY, :+)
    @timeline = artist_listening.timeline(@history_window) if @archive_available
    @recording_count = records.size
    @recording_sort = %w[plays title length recent].find { |sort| sort == params[:recording_sort] } || "plays"
    @recording_rows = records.map { |record| [ record, stats.fetch(record.id, CatalogListening::EMPTY) ] }
    @recording_rows.sort_by! do |record, totals|
      key = case @recording_sort
      when "title" then record.title.downcase
      when "length" then -(record.canonical_duration_ms || 0)
      when "recent" then -(totals.last_played&.to_i || 0)
      else -totals.plays
      end
      [ key, record.title.downcase, record.id ]
    end
    @play_bar_max = @recording_rows.map { |_, totals| totals.plays }.max.to_i
    @recording_page = params[:recording_page].to_i.clamp(0, [ (@recording_count - 1) / 10, 0 ].max)
    @recording_rows = @recording_rows.slice(@recording_page * 10, 10) || []

    external_ids = memberships.values.flatten(1).map(&:last).uniq - records.map(&:id)
    stats.merge!(CatalogListening.new(recording_plays(external_ids)).by_recording) if external_ids.any?
    rows = releases.map do |release|
      totals = memberships.fetch(release.id, []).map { |_, id| stats.fetch(id, CatalogListening::EMPTY) }
      [ release, totals.reduce(CatalogListening::EMPTY, :+) ]
    end
    ranked, other = rows.partition { |release, totals| ranking.include?(release, has_plays: totals.plays.positive?) }
    @release_rows = ranked.sort_by { |release, totals| [ -totals.milliseconds, release.title.downcase, release.id ] }
    @unranked_releases = other.map(&:first).select(&:catalog_verified_at).sort_by { |release| [ release.title.downcase, release.id ] }
    @time_bar_max = @release_rows.first&.last&.milliseconds.to_i
  end

  def section
    @section = request.path_parameters.fetch(:section).to_s
    @model = MODELS.fetch(@section)
  end

  def with_artist_credits(records)
    case @section
    when "recordings" then records.includes(:canonical_membership, :latest_description_decision, recording_artists: :artist)
    when "releases" then records.includes(release_artists: :artist)
    else records
    end
  end

  def catalog_scope
    return @model.all unless @profile_catalog

    case @section
    when "artists" then @profile_catalog.artists
    when "releases" then @profile_catalog.releases
    when "recordings" then @profile_catalog.recordings
    end
  end

  def listening_user
    @public_profile&.owner || current_user
  end

  def recording_plays(ids)
    if @profile_catalog
      @profile_catalog.catalog_plays.where("effective_resolution.recording_id IN (?)", EffectiveRecordingMembership.ids_for(ids).presence || [ nil ])
    else
      RecordingResolution::Ledger.for_recordings(current_user, ids)
    end
  end
end
