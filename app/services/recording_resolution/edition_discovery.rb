module RecordingResolution
  class EditionDiscovery
    MAX_LOOKUPS = 2
    MAX_SLOTS = 100
    MAX_ORIGINAL_LOOKUPS = 25

    attr_reader :tracklists, :construction_editions, :pending_original_group, :release_errors

    def initialize(musicbrainz, session, artist_mbid: nil)
      @musicbrainz = musicbrainz
      @session = session
      @artist_mbid = artist_mbid
    end

    def call(surface, candidates, checked:, attempted:, search:, review_alternative: false, preferred: nil, origins: true, retained: [], recovering: false, retry_ids: [], contribution: false, version_conflict: false)
      @recovering = recovering
      @version_conflict = version_conflict
      @interpretation = TitleInterpretation.call(surface.track)
      @pending_original_group = nil
      @tracklists = {}
      @release_errors = []
      @construction_editions = {}
      results = ([ checked ].compact + retained.select { |edition| DiscoveryTitle.release_context?(surface.album, edition) }).uniq { |edition| edition["id"] }
      results.each { |edition| retain(edition.fetch("id"), edition) }
      contributed = contribution && preferred && (retained.find { |edition| edition["id"] == preferred } || lookup(preferred))
      if contributed
        begin
          CanonicalCatalog::Edition.new(contributed, preferred)
          retain(preferred, contributed)
          results = (results + [ contributed ]).uniq { |edition| edition["id"] }
        rescue CanonicalCatalog::Store::Unverified => error
          @release_errors << { "edition_mbid" => preferred, "message" => error.message }
        end
      end
      @retry_ids = (retry_ids - @tracklists.keys - [ attempted ]).first(1)
      @retry_ids.each do |id|
        edition = lookup(id, album: surface.album)
        results << edition if edition
      end
      found = results.flat_map do |edition|
        appearances(surface, edition, require_album_context: !(contribution && edition["id"] == preferred))
      end
      if contribution
        unless found.any? { |row| row.dig("release_discovery", "id") == preferred } ||
            release_errors.any? { |error| error["edition_mbid"] == preferred }
          message = contributed ? "The checked edition has no matching credited track" : "The release is not available for verification yet"
          @release_errors << { "edition_mbid" => preferred, "message" => message, "awaiting_publication" => contributed.nil? }
        end
        return found
      end
      if surface.album.present? && search && (found.empty? || retained.empty? || @retry_ids.any? || (@version_conflict && incompatible?(surface, found)))
        related_editions(surface, candidates, attempted || checked&.fetch("id", nil), results:) do |edition|
          next if results.any? { |result| result["id"] == edition["id"] }

          results << edition
          retain(edition.fetch("id"), edition)
          found.concat(appearances(surface, edition))
          break if @recovering && @interpretation.nil? && verified_original_with_match?(surface, edition)
        end
      end
      retain(attempted, nil) if attempted && checked.nil? && release_request(attempted)
      return found if @recovering && !origins && preferred.nil? && @interpretation.nil? && results.any? { |edition| verified_original_with_match?(surface, edition) }

      # Preserve a fixed fallback budget even when search supplies many releases.
      unless preferred || review_alternative || results.empty?
        return scan_original_editions(surface, candidates, found, origins:)
      end

      references = candidates.filter_map do |candidate|
        next if found.any? { |row| row["id"] == candidate["id"] }

        Array(candidate["releases"]).find { |release| Clients::Musicbrainz::MBID.match?(release["id"].to_s) }&.fetch("id")
      end
      [ preferred, *references ].compact.uniq.reject { |id| @tracklists.key?(id) || id == attempted }
        .first(1).each do |id|
        tracklist = nil
        local = Release.find_by(ingested_from_release_mbid: id)
        tracklist = ReviewRelease.from_local(local) if local
        if tracklist
          @tracklists[id] = tracklist
        else
          edition = lookup(id)
          found.concat(appearances(surface, edition)) if edition
        end
      end
      scan_original_editions(surface, candidates, found, origins:)
    end

    private

    def scan_original_editions(surface, candidates, found, origins:)
      # Recording searches can return only the unseparated act or medley.
      # Check already-bounded same-day editions for an exact credited slot.
      matching_candidate = candidates.any? do |candidate|
        DiscoveryTitle.recording_match?(surface.track, candidate["title"], candidate["artist-credit"]) &&
          artist_matches?(surface, candidate)
      end
      edition_qualified = DiscoveryTitle.album_base(surface.album) != surface.album
      launch_unchecked = edition_qualified && @construction_editions.values.none? { |edition| CanonicalCatalog::Edition.original_context?(edition) }
      needs_slot = (found.empty? && !matching_candidate) || launch_unchecked ||
        (@version_conflict && (found.empty? || incompatible?(surface, found)))
      return found unless origins || needs_slot

      known_editions = @construction_editions.keys
      retain_original_editions
      added = @construction_editions.except(*known_editions).values
      seen = found.pluck("id").to_set
      found + added.flat_map { |edition| appearances(surface, edition) }.reject { |row| seen.include?(row["id"]) }
    end

    def incompatible?(surface, candidates)
      Ranking.incompatible_versions_only?(Ranking.call(surface, {
        "candidates" => candidates, "title_interpretation" => @interpretation,
        "construction_editions" => @construction_editions.values, "contextual_ranking" => true
      }, source_hints: true))
    end

    def retain_original_editions
      context = @construction_editions.values.first
      return unless context

      group = context.fetch("release-group")
      return if @construction_editions.values.any? do |data|
        edition = CanonicalCatalog::Edition.new(data, data.fetch("id"))
        edition.standard_program_review&.key?("ordered_recording_mbids") && edition.reviewed_standard_program?
      rescue CanonicalCatalog::Store::Unverified
        false
      end

      title = group["title"].presence || DiscoveryTitle.album_base(context["title"])
      references = @musicbrainz.collection_editions(@session, group.fetch("id"), limit: MAX_ORIGINAL_LOOKUPS).select do |row|
        row["date"] == group["first-release-date"] &&
          DiscoveryTitle.match?(DiscoveryTitle.album_base(row["title"]), title)
      end
      references = references.reject { |row| @construction_editions.key?(row["id"]) }
      @pending_original_group = group["id"] if references.size > MAX_ORIGINAL_LOOKUPS
      references.first(MAX_ORIGINAL_LOOKUPS).each do |row|
        id = row.fetch("id")
        edition = @musicbrainz.edition(@session, id, catalog: true)
        unless edition && edition.dig("release-group", "id") == group["id"] &&
            CanonicalCatalog::Edition.original_context?(edition)
          raise CanonicalCatalog::Store::Unverified, "Original edition could not be verified"
        end
        CanonicalCatalog::Edition.new(edition, id)
        retain(id, edition)
      rescue CanonicalCatalog::Store::Unverified
        @pending_original_group = group["id"]
      end
    rescue ProviderError => error
      raise if error.deferred

      @pending_original_group = group["id"]
    rescue CanonicalCatalog::Store::Unverified
      @pending_original_group = group["id"]
    end

    def retain(id, edition)
      if edition && CanonicalCatalog::Edition.collection_context?(edition) &&
          Array(edition["media"]).sum { |medium| Array(medium["tracks"]).size } <= MAX_SLOTS
        @construction_editions[id] = edition
      end
      request = release_request(id)
      @tracklists[id] = (edition ? ReviewRelease.project(edition) : { "state" => "missing" }).merge(
        "provider" => "musicbrainz", "retrieved_at" => request&.fetch("retrieved_at", nil))
    end

    def release_request(id)
      @session.provenance.reverse.find { |entry| entry["endpoint"] == "/ws/2/release/#{id}" }
    end

    def lookup(id, album: nil)
      edition = @musicbrainz.edition(@session, id, catalog: true)
      edition = nil unless edition&.fetch("id", nil) == id && (!album || DiscoveryTitle.release_context?(album, edition))
      retain(id, edition)
      edition
    rescue ProviderError => error
      raise if error.deferred

      @release_errors << release_error(error, id)
      @tracklists[id] = { "state" => "unavailable", "provider" => "musicbrainz", "http_status" => error.http_status }.compact
      nil
    end

    def release_error(error, id)
      { "edition_mbid" => id, "message" => error.message, "http_status" => error.http_status }.compact
    end

    def verified_original_with_match?(surface, data)
      edition = CanonicalCatalog::Edition.new(data, data.fetch("id"))
      CanonicalCatalog::Construction.originals([ edition ]).any? && appearances(surface, data).any?
    rescue CanonicalCatalog::Store::Unverified
      false
    end

    def related_editions(surface, candidates, attempted, results:)
      references = candidates.flat_map { |candidate| Array(candidate["releases"]) }
      refs = references.uniq { |row| row["id"] }.select { |row| DiscoveryTitle.release_context?(surface.album, row) }
      unless (@retry_ids.any? && results.any?) || refs.any? { |ref| DiscoveryTitle.displayed_edition?(surface.album, ref) }
        search = @musicbrainz.release_candidates(@session, artist: surface.artist, title: DiscoveryTitle.album_base(surface.album), artist_mbid: @artist_mbid)
          .select { |row| DiscoveryTitle.release_context?(surface.album, row) }
        refs = (search + refs).uniq { |row| row["id"] }
      end
      alternate_take = TitleInterpretation.alternate_take(@interpretation)
      if @retry_ids.any? || alternate_take
        # Resume exact failed album evidence and independently examine the bounded
        # release group, even when the recording page contained only later mixes.
        group = (results + refs).filter_map { |row| row.dig("release-group", "id") }.first
        if group
          begin
            options = alternate_take ? { media: true } : {}
            refs = (@musicbrainz.collection_editions(@session, group, limit: MAX_ORIGINAL_LOOKUPS, **options) + refs)
              .select { |row| DiscoveryTitle.release_context?(surface.album, row) }.uniq { |row| row["id"] }
          rescue ProviderError, CanonicalCatalog::Store::Unverified
            @pending_original_group = group
          end
        end
      end
      refs = refs.reject { |row| row["id"] == attempted || (@recovering && @tracklists.key?(row["id"])) }
      remaining = MAX_LOOKUPS - @retry_ids.size - (attempted ? 1 : 0)
      mastering_year = TitleInterpretation.mastering_year(@interpretation) ||
        TitleInterpretation.mastering_year(TitleInterpretation.call(surface.album))
      prioritize_original = @recovering && @interpretation.nil?
      refs.sort_by do |row|
        [ (@retry_ids.any? && row["date"].to_s.match?(/\A\d{4}-\d{2}-\d{2}\z/) ? row["date"] : "9999"),
          DiscoveryTitle.displayed_edition?(surface.album, row) ? 0 : 1,
          alternate_take ? -Array(row["media"]).sum { |medium| medium["track-count"].to_i } : 0,
          mastering_year && row["date"].to_s.start_with?(mastering_year.to_s) ? 0 : 1,
          !prioritize_original ? 0 : (row["date"].to_s.match?(/\A\d{4}-\d{2}-\d{2}\z/) ? 0 : 1),
          prioritize_original ? row["date"].to_s : "",
          prioritize_original && row["disambiguation"].present? ? 1 : 0, row["id"].to_s ]
      end
        .filter_map { |row| row["id"] if Clients::Musicbrainz::MBID.match?(row["id"].to_s) }.uniq.first(remaining).each do |id|
        edition = if @recovering
          lookup(id, album: surface.album)
        else
          data = @musicbrainz.edition(@session, id, catalog: true)
          data if data && data["id"] == id && DiscoveryTitle.release_context?(surface.album, data)
        end
        yield edition if edition
      rescue ProviderError => error
        raise if @release_errors.empty?

        @release_errors << release_error(error, id)
        break
      end
    end

    def appearances(surface, edition, require_album_context: true)
      id = edition["id"]
      return [] unless Clients::Musicbrainz::MBID.match?(id.to_s)
      return [] if require_album_context && !DiscoveryTitle.release_context?(surface.album, edition)

      media = Array(edition["media"])
      return [] unless media.sum { |medium| Array(medium["tracks"]).size } <= MAX_SLOTS

      media.flat_map do |medium|
        tracks = medium["tracks"]
        # Incomplete media cannot add recordings based on a fragment.
        next [] unless tracks.is_a?(Array) && tracks.size == medium["track-count"]

        tracks.filter_map do |slot|
          recording = slot["recording"]
          next unless recording && Clients::Musicbrainz::MBID.match?(recording["id"].to_s) && artist_matches?(surface, recording)
          caption_matches = caption_matches?(surface, slot, recording) ||
            (!require_album_context && Musicbrainz::EditorialTitle.match?(surface.track, slot["title"], publication: edition["title"]))
          next unless caption_matches

          relationship = if !require_album_context
            "contributed_edition"
          elsif DiscoveryTitle.displayed_edition?(surface.album, edition)
            "matching_catalog_caption"
          else
            "related_catalog_title"
          end
          appearance = edition.slice("id", "title", "disambiguation", "date", "country", "release-group").merge(
            "relationship" => relationship,
            "medium" => medium["position"], "position" => slot["position"], "track_mbid" => slot["id"],
            "track_title" => slot["title"], "track_length" => slot["length"])
          recording.merge("release_discovery" => appearance, "releases" => [ edition.slice("id", "title", "date", "country") ])
        end
      end
    end

    def caption_matches?(surface, slot, recording)
      DiscoveryTitle.album_slot_match?(surface.track, slot["title"], @interpretation,
        credits: slot["artist-credit"].presence || recording["artist-credit"])
    end

    def artist_matches?(surface, recording)
      credits = Array(recording["artist-credit"])
      return credits.any? { |credit| credit.dig("artist", "id") == @artist_mbid } if @artist_mbid

      names = credits.flat_map { |credit| [ credit["name"], credit.dig("artist", "name") ] }
      names << credits.map { |credit| "#{credit['name']}#{credit['joinphrase']}" }.join

      names.any? { |name| DiscoveryTitle.match?(name, surface.artist) }
    end
  end
end
