class PlaysArchive
  attr_reader :query, :date, :before, :plays, :older, :previous_day, :next_day, :day

  def initialize(listener:, source:, query:, date:, before:, unresolved:, zone:, returning_from_resolution: false)
    @zone = zone
    @query = query.is_a?(String) ? query.strip.first(100) : ""
    @date = parse_date(date)
    @before = before.presence
    @unresolved = unresolved
    # Use one null test so PostgreSQL estimates one effective attribution per play
    # and can stop at the page limit on the chronological index.
    observations = if unresolved
      RecordingResolution::Ledger.effective(listener).merge(source).unscope(:select)
        .where("COALESCE(effective_resolution.recording_id, effective_resolution.song_id) IS NULL")
    else
      source.visible_to(listener)
    end
    if @query.present?
      pattern = "%#{Scrobble.sanitize_sql_like(@query)}%"
      source_matches = observations.where(<<~SQL, pattern:)
        payload->>'artist_name' ILIKE :pattern OR payload->>'track_name' ILIKE :pattern
          OR payload->>'album_name' ILIKE :pattern
      SQL
      named = canonical_name_matches(listener, source, pattern) unless unresolved
      observations = named ? source_matches.or(observations.where(id: named)) : source_matches
    end

    @plays, @older = ListeningPage.fetch(through_date(observations), before: @before, cursor_scope: source)
    if @plays.empty? && @before && !(returning_from_resolution && unresolved)
      cursor = source.find(@before)
      @date = [ @date, local_day(cursor.played_at) ].compact.min
      @before = nil
      @plays, @older = ListeningPage.fetch(through_date(observations), before: nil)
    end
    if returning_from_resolution && unresolved
      @date = local_day(@plays.first.played_at) if @date && @plays.any? && local_day(@plays.first.played_at) < @date
      @date ||= local_day(source.find(@before).played_at) if @before && @plays.empty?
    end
    @day = (local_day(@plays.first.played_at) if @before && @plays.any?) || @date ||
      (@plays.first && local_day(@plays.first.played_at))
    return unless @day

    earlier = observations.where(played_at: ...midnight(@day)).reorder(played_at: :desc).pick(:played_at)
    later = observations.where(played_at: midnight(@day + 1)..).reorder(played_at: :asc).pick(:played_at) if historical?
    @previous_day = local_day(earlier) if earlier
    @next_day = local_day(later) if later
  end

  def unresolved? = @unresolved
  def historical? = date.present? || before.present?
  def filter_date = historical? ? day : nil

  def parameters
    { q: query.presence, date: date&.iso8601, before:, resolution: ("unresolved" if unresolved?) }.compact
  end

  private

  def canonical_name_matches(listener, source, pattern)
    names = CanonicalCatalog::Names
    recordings = names.search_ids(Recording, pattern)
    songs = names.search_ids(Song, pattern)
    artists = names.search_ids(Artist, pattern)
    releases = names.search_ids(Release, pattern)
    artist_recordings = RecordingArtist.where(artist_id: artists).select(:recording_id)
    release_recordings = CatalogTrackSlot.where(release_id: Release.where(id: releases).where.not(catalog_verified_at: nil))
      .select(:recording_id)
    ids = Recording.where(id: recordings).or(Recording.where(id: artist_recordings)).or(Recording.where(id: release_recordings))
    recording_ids = ids.pluck(:id)
    song_ids = Song.where(id: songs).pluck(:id)
    return if recording_ids.empty? && song_ids.empty?

    RecordingResolution::Ledger.for_named_catalog(listener, recording_ids:, song_ids:).merge(source)
      .unscope(:select).select(:id).reorder(nil)
  end

  def through_date(observations)
    date ? observations.where(played_at: ...midnight(date + 1)) : observations
  end

  def midnight(day)
    @zone.local(day.year, day.month, day.day).utc
  end

  def local_day(time)
    time.in_time_zone(@zone).to_date
  end

  def parse_date(value)
    return unless value.is_a?(String) && value.match?(/\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z/)

    day = Date.iso8601(value)
    day if day.year.between?(1, 9998)
  rescue Date::Error
    nil
  end
end
