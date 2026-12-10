module ResolutionWorkspaceHelper
  def resolution_dashboard_version(snapshot, refreshing)
    return "pending" unless snapshot

    [ snapshot.fetch("captured_at"), refreshing ? "refreshing" : "fresh",
      *snapshot.fetch("recommendations").pluck("observation_id") ].join("/")
  end

  def dashboard_recommendation_reason(reason)
    count = number_with_delimiter(reason["count"])
    case reason.fetch("key")
    when "plays" then "#{count} #{'Play'.pluralize(reason.fetch('count'))} awaiting resolution"
    when "related_resolved" then "#{count} related #{'surface'.pluralize(reason.fetch('count'))} already resolved"
    when "related_pending" then "#{count} related unresolved #{'surface'.pluralize(reason.fetch('count'))}"
    when "recent" then "Recently listened to"
    when "release" then "Release title matches the catalog"
    when "local_names" then "Names match existing catalog evidence"
    when "retained" then "Candidate evidence retained"
    when "new_evidence" then "New related evidence available"
    end
  end

  def resolution_release_contexts(assessment, candidates)
    candidates.index_with do |candidate|
      id = candidate.fetch("id")
      identity = resolution_recording_identity(assessment, id)
      CanonicalCatalog::ReviewedConstruction.for(assessment, id, source_ids: identity.source_ids || [ id ])
    end
  end

  def resolution_admission_available?(contexts, confirmation)
    CanonicalCatalog::IndependentPublication.enabled? && @may_manage_observation && @assessment_matches_claims &&
      @unresolved_count.positive? && @inherited_head&.recording_id.nil? && !@current_song && !@release_review&.policy &&
      !confirmation&.fetch(:ready) && contexts.values.none?(&:any?) && @catalog_context.recordings.none?(&:verified_release_membership?)
  end

  def resolution_recording_identity(assessment, mbid)
    (@resolution_recording_identities ||= {})[[ assessment.id, mbid ]] ||= CanonicalCatalog::RecordingIdentity.new(assessment, mbid)
  end

  def resolution_distinct_recording_count(assessment, candidates)
    candidates.map do |candidate|
      mbid = candidate.fetch("id")
      identity = resolution_recording_identity(assessment, mbid)
      identity.recording ? [ :canonical, identity.recording.effective_recording.id ] : [ :sources, (identity.source_ids || [ mbid ]).sort ]
    end.uniq.size
  end

  def resolution_merge_choices(candidates)
    candidates.filter_map do |candidate|
      recording = @catalog_context.recording_for(candidate.fetch("id"))
      recording.effective_recording if recording&.admitted_releases&.any?(&:catalog_verified_at)
    end.uniq.first(21)
  end

  def resolution_effective_choices(candidates, selected)
    groups = candidates.group_by do |candidate|
      recording = @catalog_context.recording_for(candidate.fetch("id"))
      recording&.canonical_membership ? [ :effective, recording.effective_recording.id ] : [ :source, candidate.fetch("id") ]
    end
    groups.values.map { |group| group.include?(selected) ? selected : group.first }
  end

  def resolution_selected_candidate(candidates, ranking, contexts, requested, current)
    selected = candidates.find { |candidate| candidate["id"] == requested }
    selected ||= candidates.find { |candidate| candidate["id"] == current }
    return selected if selected

    return if RecordingResolution::Ranking.incompatible_versions_only?(ranking)

    scores = ranking.to_h { |entry| [ entry["recording_mbid"], entry["score"] ] }
    candidates.find { |candidate| scores[candidate["id"]] == ranking.first["score"] && contexts.fetch(candidate).any? } || candidates.first
  end

  def resolution_publication_alternatives(selected, confirmation, compatible, contexts, ranks)
    return [] unless selected && confirmation && !@release_review&.policy

    selected_groups = confirmation.fetch(:plan).proposals.map { |proposal| publication_group(proposal) }.to_set
    return [] if selected_groups.empty?

    (compatible - [ selected ]).select do |candidate|
      mbid = candidate.fetch("id")
      next false unless ranks.dig(mbid, "inputs", "artist_name", "state") == "positive" && contexts.fetch(candidate).any?

      identity = resolution_recording_identity(@assessment, mbid)
      plan = CanonicalCatalog::ResolutionPlan.new(@assessment, mbid, @affected_count, identity:, contexts: contexts.fetch(candidate))
      plan.proposals.any? { |proposal| !selected_groups.include?(publication_group(proposal)) }
    end
  end

  def publication_group(proposal)
    proposal.construction.base.data.dig("release-group", "id")
  end

  def resolution_confirmation(selected, contexts)
    return unless selected

    mbid = selected.fetch("id")
    identity = resolution_recording_identity(@assessment, mbid)
    if contexts.empty? && @may_manage_observation && @assessment_matches_claims && !@release_review&.policy
      equivalences = CanonicalCatalog::ReviewedRecordingEquivalence.choices(@assessment, mbid)
    end
    if @may_manage_observation && @assessment_matches_claims && !@release_review&.policy
      catalog_equivalences = CanonicalCatalog::ReviewedRecordingEquivalence.catalog_choices(@assessment, mbid) unless identity.recording
      equivalence = (Array(equivalences) + Array(catalog_equivalences)).find { |choice| choice.key == params[:equivalence_reference] }
    end
    if equivalence
      identity.use_reviewed_equivalence(equivalence)
      contexts = CanonicalCatalog::ReviewedConstruction.for(@assessment, mbid, source_ids: identity.source_ids)
    end
    plan = CanonicalCatalog::ResolutionPlan.new(@assessment, mbid, @affected_count, identity:, contexts:)
    membership = plan.recording&.verified_release_membership?
    comparison = CanonicalCatalog::ReleaseComparison.new(plan.proposals)
    requested_configuration = comparison.representative_for(params[:edition]) if params[:edition].present? && params[:review_edition].blank?
    invalid_edition = params[:edition].present? && requested_configuration.nil?
    ready = @may_manage_observation && @assessment_matches_claims &&
      (plan.proposals.any? || (membership && !invalid_edition))
    song_options = if ready && !RecordingResolution::SongRecognition.association_head(plan.recording)
      RecordingResolution::SongRecognition.new(@assessment, mbid).candidates
    else
      []
    end
    { song_options:, plan:, contexts:, equivalences:, catalog_equivalences:, equivalence:, membership:, comparison:, selected: requested_configuration, invalid_edition:, ready: }
  end

  def supplementary_research_details(evidence)
    histories = evidence.fetch("recording_publications", {}).values
    failures = histories.flat_map { |history| history.fetch("group_errors", {}).values + [ history["error"], history["optional_error"] ].compact }
    failures += Array(evidence["release_lookup_errors"]) + Array(evidence["recording_search_failures"])
    failures << evidence.dig("reason_details", "provider_temporarily_unavailable")
    statuses = failures.compact.pluck("http_status").compact.uniq.sort
    details = []
    details << "Some release appearances could not be checked." if histories.any? { |history| history["appearance_browse_incomplete"] }
    if histories.any? { |history| history["pending"] || history["optional_error"] || Array(history["pending_groups"]).any? } ||
        Array(evidence["release_lookup_errors"]).any?
      details << "Research on other editions or recording candidates is incomplete."
    end
    details << "The recording search did not finish." if Array(evidence["recording_search_failures"]).any?
    details << "MusicBrainz HTTP #{statuses.join(', ')}." if statuses.any?
    details.join(" ")
  end

  def resolution_edition_options(proposals)
    bases = proposals.map { |item| item.construction.base }
    sequences = bases.map(&:slots)
    difference = (0...sequences.map(&:size).max).find do |index|
      slots = sequences.map { |sequence| sequence[index] }
      slots.any?(&:nil?) || slots.combination(2).any? do |left, right|
        CanonicalCatalog::TrackComparison.compare(left, right) == :different
      end
    end
    bases.map do |base|
      data = base.data
      slot = base.slots[difference] if difference
      label = [ data["title"], data["country"], pluralize(base.slots.size, "track") ].compact
      if slot
        label << "Track #{difference + 1}: #{slot[:title]}"
      elsif difference.nil?
        label << "Source recording identity needs review"
      end
      [ label.join(" · "), data.fetch("id") ]
    end
  end

  def resolution_configuration_label(base, standard: false, include_year: true)
    data = base.data
    adjective = CanonicalCatalog::ConfigurationEvidence.mix(data)
    adjective ||= "standard" if standard && data.dig("release-group", "primary-type") == "Album"
    kind = data.dig("release-group", "primary-type").to_s.downcase
    [ data.dig("release-group", "title").presence || data.fetch("title"),
      resolution_candidate_credit(data).presence, (data.fetch("date").first(4) if include_year),
      [ "#{base.slots.size}-track", adjective, kind.presence || "configuration" ].compact.join(" ") ].compact.join(" · ")
  end

  def resolution_source_edition(source)
    fields = [ source["title"], resolution_release_date(source["date"]), source["country"],
      Array(source["media"]).pluck("format").compact.uniq.join(" / ").presence, source["disambiguation"] ].compact
    link_to fields.join(" · "), "https://musicbrainz.org/release/#{source.fetch('id')}"
  end

  def resolution_release_date(date)
    date.to_s.match?(/\A\d{4}-\d{2}-\d{2}\z/) ? Date.iso8601(date).strftime("%B %-d, %Y") : date
  end

  def resolution_publication_label(recording_mbid, edition)
    appearances = @assessment&.evidence&.dig("recording_publications", recording_mbid, "verified_publications")
    appearance = Array(appearances).find { |row| row["id"] == edition["id"] }
    case appearance&.fetch("precedence")
    when "earliest" then "Earliest verified publication"
    when "uncertain" then "Possible original publication · precedence unresolved"
    when "later" then "Later verified appearance"
    end
  end

  def resolution_publication_date(date, formatted: true)
    precision = case date.to_s
    when /\A\d{4}\z/ then "year only"
    when /\A\d{4}-\d{2}\z/ then "month only"
    end
    [ formatted ? resolution_release_date(date) : date, precision ].compact.join(" · ")
  end

  def resolution_shared_candidate_labels(candidates)
    groups = candidates.group_by do |candidate|
      [ candidate.fetch("title"), resolution_candidate_credit(candidate), recording_duration(candidate["length"]) ]
    end
    groups.values.select(&:many?).flatten.to_set
  end

  def resolution_candidate_association(candidate, contexts, assessment:)
    mbid = candidate.fetch("id")
    publications = Array(assessment.evidence.dig("recording_publications", mbid, "verified_publications")).index_by { |row| row["id"] }
    bases = contexts.map { |item| item.construction.base }.sort_by do |base|
      precedence = publications.dig(base.data["id"], "precedence")
      [ %w[earliest uncertain later].index(precedence) || 3,
        base.data.dig("release-group", "primary-type") == "Album" ? 0 : 1, base.data.fetch("date") ]
    end
    source_ids = resolution_recording_identity(assessment, mbid).source_ids || [ mbid ]
    slots = bases.to_h do |base|
      [ base, base.slots.index { |slot| source_ids.include?(slot.dig(:recording, "id")) } ]
    end
    base, slot = slots.find { |_, match| match }
    unless base
      appearances = Array(candidate["releases"]).select { |release| release["title"].present? && release["date"].present? }
      appearance = appearances.min_by { |release| release.values_at("date", "title").push(release["id"].to_s) }
      return [ appearance["title"], appearance["date"], "Appearance" ].join(" · ") if appearance
      return
    end

    label = [ resolution_publication_label(mbid, base.data) || "Verified original", base.data.fetch("title"), base.data.fetch("date").first(4) ]
    group = base.data.dig("release-group", "id")
    positions = slots.filter_map do |edition, match|
      match if edition.data.dig("release-group", "id") == group
    end
    label << "Track #{slot + 1}" if positions.uniq.size == 1
    label.join(" · ")
  end

  def resolution_later_publication(assessment, mbid, contexts)
    publication = assessment.evidence.dig("recording_publications", mbid) || {}
    appearance = publication["earliest_publication"]
    return unless appearance && appearance["date"]

    group_ids = Array(publication["original_groups"])
    earlier_base = contexts.values.flatten.map { |proposal| proposal.construction.base.data }
      .select { |base| group_ids.include?(base.dig("release-group", "id")) && base["date"] < appearance["date"] }
      .min_by { |base| base["date"] }
    [ appearance, earlier_base ] if earlier_base
  end

  def resolution_candidate_credit(candidate)
    Array(candidate["artist-credit"]).filter_map do |credit|
      credit.dig("artist", "name").presence || credit["name"].presence
    end.join(", ").presence || "Artist credit unavailable"
  end
end
