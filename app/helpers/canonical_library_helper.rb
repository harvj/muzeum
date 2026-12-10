module CanonicalLibraryHelper
  def musical_identity_edit_head(entry, decision, personal:)
    return decision&.id if personal || !entry.is_a?(Artist)

    MusicalIdentity::AutomaticAssignment.shared_head(entry, decision)
  end

  def preload_canonical_names(entries)
    @canonical_names ||= {}
    entries = entries.compact.uniq.reject { |entry| @canonical_names.key?([ entry.class, entry.id ]) }
    @canonical_names.merge!(CanonicalCatalog::Names.load(entries, listener: current_user))
  end

  def canonical_names_for(entry)
    key = [ entry.class, entry.id ]
    preload_canonical_names([ entry ]) unless @canonical_names&.key?(key)
    @canonical_names.fetch(key)
  end

  def catalog_title(entry)
    canonical_names_for(entry).primary
  end

  def canonical_original_name(entry)
    subtitle = canonical_names_for(entry).subtitle
    tag.span(subtitle, class: "canonical-original-name") if subtitle.present?
  end

  def catalog_link(entry, title: nil, badges: true, publication_title: nil)
    names = canonical_names_for(entry)
    caption = title || (publication_title unless names.preferred?) || names.primary
    link = entity_link(caption, catalog_entry_path(entry))
    safe_join([ (musical_identity_badge(entry) if badges),
      entry.is_a?(Recording) ? recording_identity_title(entry, link) : link,
      (recording_variant_label(entry.mbid) if badges && entry.is_a?(Recording)) ])
  end

  def recording_identity_title(recording, title = nil)
    title ||= catalog_title(recording)
    description = recording&.version_description.presence
    return title unless description

    safe_join([ title, tag.small(description, class: "muted recording-version-description") ], " ")
  end

  def recording_variant_label(mbid)
    variant = CanonicalCatalog::RecordingVariant.for(mbid)
    return unless variant

    tag.span(" · #{variant.fetch('label')} (#{variant.fetch('status')})", class: "muted")
  end

  def musical_identity(entry)
    @musical_identities&.fetch([ entry.class.name, entry.id ], nil)
  end

  def inherited_musical_identity(entry)
    @inherited_musical_identities&.fetch([ entry.class.name, entry.id ], nil)
  end

  def effective_musical_colors(entry)
    inherited_musical_identity(entry)&.fetch(:colors) || musical_identity(entry)&.effective_colors || []
  end

  def musical_identity_attributes(entry)
    colors = effective_musical_colors(entry)
    %i[identity_first identity_second].zip(colors).filter_map { |position, color| [ position, color ] if color }.to_h
  end

  def musical_identity_badge(entry, detailed: false)
    colors = effective_musical_colors(entry)
    return if colors.empty? && !detailed

    label = colors.map { |color| MusicalIdentity::Palette::CHARACTERS.fetch(color) }.to_sentence.presence || "Neutral"
    if (inherited = inherited_musical_identity(entry))
      label += " · inherited from #{inherited.fetch(:artists).map(&:name).to_sentence}"
    end
    path, data = if @public_profile || !current_user
      [ guide_path(anchor: "musical-identity-colors"), {
        action: "guide-reference#open", url: guide_concept_path("musical-identity-colors")
      } ]
    else
      [ polymorphic_path([ :musical_identity, entry ]), { action: "musical-identity#open" } ]
    end
    link_to(path, class: "identity-badge",
      data: { **data, turbo_prefetch: false, **musical_identity_attributes(entry) },
      aria: { label: "Musical identity for #{catalog_title(entry)}: #{label}" }) do
      tag.span(class: "identity-swatch", aria: { hidden: true })
    end
  end

  def catalog_entry_path(entry, **options)
    if @public_profile
      public_send("public_profile_#{entry.model_name.singular_route_key}_path", @public_profile, entry, **options)
    else
      polymorphic_path(entry, **options)
    end
  end

  def catalog_index_path(section, **options)
    if @public_profile
      public_send("public_profile_#{section}_path", @public_profile, **options)
    else
      public_send("#{section}_path", **options)
    end
  end

  def catalog_import_path(entry)
    case entry
    when Artist then import_artist_path(entry)
    when Release then import_release_path(entry)
    when Recording then import_recording_path(entry)
    end
  end

  def catalog_artists(entry, badges: true)
    credits = entry.is_a?(Release) ? entry.release_artists : entry.recording_artists
    preload_canonical_names(credits.map(&:artist))
    links = credits.map { |credit| catalog_link(credit.artist, badges:) }
    safe_join(links, ", ")
  end

  def canonical_program_country(release, configuration)
    review = CanonicalCatalog::Edition::STANDARD_PROGRAMS[release.release_group_mbid]
    return unless review&.fetch("territory_evidence", nil).present?
    return unless review["reference"] == (configuration&.edition_mbid || release.ingested_from_release_mbid)

    review["program_territory"]
  end

  def catalog_release_date(release, selection: @release_selection)
    date = selection ? selection.date(release) : EffectiveReleaseDate.for(release)
    return "Date unknown" unless date.iso

    day = date.first_day
    label = case date.iso.length
    when 4 then date.iso
    when 7 then day.strftime("%B %Y")
    else day.strftime("%B %-d, %Y")
    end
    tag.time(label, datetime: date.iso, class: "catalog-release-date")
  end

  def import_status(request, verified: false)
    case request&.state
    when "pending" then request.failure.present? ? "Pending retry" : "Pending enrichment"
    when "refreshing" then "Refreshing"
    when "imported" then "Imported"
    when "incomplete" then "Incomplete"
    when "failed" then "Failed · retry available"
    else verified ? "Imported" : "Enrichment available"
    end
  end

  def listening_history_option(label, query)
    return tag.span(label, aria: { current: "true" }) unless query

    listening_history_link(label, query)
  end

  def listening_history_link(label, query, **options)
    link_to label, catalog_entry_path(@entry, **query), **options,
      data: { turbo_frame: "catalog-entity", turbo_action: "advance" }
  end

  def listening_window_arrow(glyph, label, date, query)
    if date
      listening_history_link glyph, query.merge(start: date.iso8601), class: "listening-window-arrow", aria: { label: }
    else
      tag.button glyph, type: "button", disabled: true, class: "listening-window-arrow", aria: { label: }
    end
  end

  def listening_calendar_labels(timeline, grouping, spacing:, from_newest: false)
    if grouping == "months"
      quarters = { 1 => "%Y", 4 => "%b", 7 => "%b", 10 => "%b" }
      return timeline.each_with_index.filter_map do |(date, _), i|
        [ i, date.strftime(quarters.fetch(date.month)) ] if quarters.key?(date.month)
      end.to_h
    end

    years = grouping == "years"
    format = { "years" => "%Y", "days" => "%m-%d" }.fetch(grouping)
    transitions = timeline.each_index.select { |i| timeline[i].first.yday == 1 } unless years
    reserved = Set.new
    labels = {}
    Array(transitions).each do |i|
      labels[i] = timeline[i].first.strftime("%Y")
      reserved.merge((i - spacing + 1)...(i + spacing))
    end
    timeline.each_with_index do |(date, _), i|
      offset = from_newest ? timeline.size - i - 1 : i
      next unless (offset % spacing).zero? && !reserved.include?(i)

      labels[i] = date.strftime(format)
    end
    labels
  end

  def recording_duration(milliseconds)
    return "Unknown" unless milliseconds

    minutes, seconds = (milliseconds / 1000).divmod(60)
    return format("%d:%02d:%02d", minutes / 60, minutes % 60, seconds) if minutes >= 60

    format("%d:%02d", minutes, seconds)
  end

  def compact_listening_time(milliseconds)
    "#{number_with_delimiter((milliseconds / 60_000.0).round)} min"
  end

  def estimated_listening_time(totals)
    return "Time unknown" if totals.plays.positive? && totals.known_durations.zero?

    compact_listening_time(totals.milliseconds)
  end

  def duration_coverage(totals)
    "Duration known for #{totals.known_durations} of #{totals.plays} plays."
  end

  def review_factor_label(key, factor)
    return factor["explanation"] unless key == "catalog_release_appearance"

    case factor.dig("provenance", "relationship")
    when "matching_catalog_caption"
      if factor["weight"] == 2
        "Checked tracklist and matching Last.fm album caption (historical scoring)"
      else
        "Checked catalog tracklist contains this recording"
      end
    when "related_catalog_title"
      "Checked catalog tracklist contains this recording"
    else
      factor["explanation"]
    end
  end

  def observed_text(value, label)
    return "#{label} missing" if value.nil?
    return "#{label} blank" if value.empty?

    value
  end

  def browser_time(time, clock: false, date_only: false)
    content_tag(:time, time.utc.strftime(date_only ? "%Y-%m-%d" : "%Y-%m-%d %H:%M UTC"),
      datetime: time.utc.iso8601, data: { controller: "local-time", local_time_clock_value: clock, local_time_date_only_value: date_only })
  end
end
