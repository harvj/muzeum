module CanonicalCatalog
  # The input is a listener's explicit review of an attributable publication.
  # It is retained as a listener assertion, separate from any provider response.
  class IndependentPublication
    Error = Class.new(StandardError)
    TYPES = %w[album single ep compilation standalone].freeze

    attr_reader :title, :date, :type, :credits, :tracks, :url

    def self.enabled?
      Rails.env.test? || ENV["MUZEUM_INDEPENDENT_ADMISSION"] == "1"
    end

    def self.matches(kind, caption)
      model = CatalogExternalIdentity::TARGETS.fetch(kind)
      field = kind == "artist" ? :name : :title
      normalized = Arel::Nodes::NamedFunction.new("LOWER", [ model.arel_table[field] ])
      records = model.where(normalized.eq(caption.to_s.strip.downcase))
        .or(model.where(id: Names.exact_ids(model, caption))).order(:id)
      records = records.where.not(catalog_verified_at: nil) if kind == "release"
      records
    end

    def self.associations_for(kind, ids)
      records = CatalogExternalIdentity.where(entity_kind: kind)
      records = case kind
      when "artist" then records.where(artist_id: ids)
      when "song" then records.where(song_id: ids)
      when "recording" then records.where(recording_id: ids)
      when "release" then records.where(release_id: ids)
      end
      records.group_by { |association| association.public_send("#{kind}_id") }
    end

    def initialize(fields)
      @title = text(fields.fetch("title"))
      @date = EffectiveReleaseDate.new(fields.fetch("date")).iso
      raise Error, "Enter a supported publication date" unless date

      @type = fields.fetch("type").presence_in(TYPES)
      raise Error, "Select the verified publication type" unless type

      @url = checked_url(fields.fetch("source_url"))
      @release_id = fields["release_id"].presence
      @credits = rows(fields, "artists", "credits", %w[name url join_phrase], 16).map do |row|
        { "name" => text(row["name"]), "url" => optional_url(row["url"]), "join_phrase" => row["join_phrase"], "artist_id" => row["artist_id"].presence }.compact
      end
      ambiguous_names = credits.group_by { |credit| credit["name"].downcase }.values.any? do |same_name|
        same_name.many? && same_name.any? { |credit| credit.values_at("url", "artist_id").all?(&:blank?) }
      end
      raise Error, "Each credited artist needs a distinct identity" unless distinct_urls?(credits) && !ambiguous_names

      @tracks = rows(fields, "program", "tracks", %w[title duration url], Edition::MAX_TRACKS).map do |row|
        duration = row["duration"]
        match = /\A(\d{1,4}):([0-5]\d)(?:\.(\d{1,3}))?\z/.match(duration.to_s.strip)
        length = (match[1].to_i * 60 + match[2].to_i) * 1000 + match[3].to_s.ljust(3, "0").to_i if match
        raise Error, "Use a verified track duration in minutes:seconds" unless length&.positive?

        { "title" => text(row["title"]), "duration_ms" => length,
          "url" => optional_url(row["url"]) || (url if type == "standalone"),
          "recording_id" => row["recording_id"].presence, "song_id" => row["song_id"].presence,
          "song_url" => optional_url(row["song_url"]) }.compact
      end
      count = Integer(fields.fetch("track_count", tracks.size).to_s, 10, exception: false)
      raise Error, "The ordered program must match the verified publication track count" unless count == tracks.size
      if type == "standalone"
        raise Error, "A standalone publication must describe exactly one published recording" unless
          tracks.one? && tracks.first.fetch("url") == url
      elsif tracks.pluck("url").include?(url)
        raise Error, "Select a release URL distinct from its track URLs"
      end
      raise Error, "Select a publication URL distinct from its credited artist URLs" if credits.pluck("url").include?(url)
      raise Error, "Track identities repeat in the supplied program" unless distinct_urls?(tracks)
    rescue KeyError
      raise Error, "Complete the publication and ordered track evidence"
    end

    def selection(observation)
      claims = observation.payload
      matches = tracks.each_index.select { |i| RecordingResolution::DiscoveryTitle.match?(claims["track_name"], tracks[i]["title"]) }
      separators = /\s*(?:,|&|\+|\bx\b|\band\b|\bwith\b)\s*/i
      artist = RecordingResolution::DiscoveryTitle.key(claims["artist_name"])
      names = credits.map { |credit| RecordingResolution::DiscoveryTitle.key(credit["name"]) }
      credited = names.include?(artist) || artist.split(separators).sort == names.sort
      raise Error, "The reviewed program must contain one matching track and support the reported artist credit" unless matches.one? && credited

      matches.first
    end

    def targets(selected: 0)
      artists = credits.map { |credit| target!("artist", credit, "name") }
      resolved_artists = artists.compact
      raise Error, "Two credits identify the same canonical artist" unless resolved_artists.uniq.size == resolved_artists.size

      release = target!("release", { "title" => title, "url" => url, "release_id" => @release_id }, "title", artists:)
      if release && !release.catalog_verified_at?
        raise Error, "The selected release needs a verified ordered program"
      end
      verified_slots = release.catalog_track_slots.base_sequence.order(:medium, :position).to_a if release&.catalog_verified_at?
      if verified_slots && verified_slots.size != tracks.size
        raise Error, "The reviewed program differs from the verified catalog edition"
      end
      recordings = tracks.map.with_index do |track, index|
        slot = verified_slots&.fetch(index)
        if slot && track.values_at("url", "recording_id").all?(&:blank?)
          raise Error, "The reviewed track differs from the verified catalog edition" unless
            slot.title == track["title"] && slot.duration_ms == track["duration_ms"]

          slot.recording
        else
          recording = target!("recording", track, "title", artists:)
          if slot && slot.recording != recording
            raise Error, "The reviewed recording differs from the verified catalog edition"
          end
          recording
        end
      end
      recording = recordings.fetch(selected)&.effective_recording
      song_head = SongRecordingDecision.heads.find_by(recording:) if recording
      song = song_target!(tracks.fetch(selected), song_head, artists)
      { artists:, release:, recordings:, song:, song_head: }
    end

    def fingerprint(plan)
      Digest::SHA256.hexdigest([ plan[:artists].map { |artist| artist&.id }, plan[:release]&.id,
        plan[:recordings].map { |recording| recording&.id }, plan[:song]&.id, plan[:song_head]&.id ].to_json)
    end

    def admit!(listener:, observation:, expected_head:, expected_targets:, expected_count:, workspace:, research:)
      Release.transaction do
        listener.lock!
        listener.managed_archive_grants.lock.find_by!(lastfm_account_id: observation.lastfm_account_id)
        RecordingSourceDecision.lock!
        surface = RecordingResolution::Ledger.attach!(observation)
        surface.lock!
        protected_ids = RecordingResolution::Decision.where(surface_id: surface.id, user_id: listener.id)
          .where.not(scrobble_id: nil).where.not(mode: "inherit")
          .where("NOT EXISTS (SELECT 1 FROM resolution_decisions successor WHERE successor.predecessor_id = resolution_decisions.id)")
          .select(:scrobble_id)
        count = workspace.matching(observation).where.not(id: protected_ids).count
        raise Error, "Matching observations changed. Review the publication again." unless count == expected_count && count.positive?

        selected = selection(observation)
        plan = targets(selected:)
        raise Error, "Catalog identities changed. Review the publication again." unless fingerprint(plan) == expected_targets

        now = Time.current
        artists = credits.zip(plan[:artists]).map do |credit, known|
          known || Artist.create!(name: credit["name"]).tap { |artist| associate(artist, credit, now) }
        end
        release = plan[:release] || create_release!(artists, now)
        recordings = tracks.zip(plan[:recordings]).map do |track, known|
          known || Recording.create!(title: track["title"], duration_ms: track["duration_ms"]).tap do |recording|
            attach_credits(recording, artists, RecordingArtist, :recording)
            associate(recording, track, now)
          end
        end
        verify_program!(release, recordings, now, research)
        recording = recordings.fetch(selected)
        ensure_song!(recording.effective_recording, listener, artists, plan)
        RecordingResolution::Ledger.record!(listener:, scrobble: observation, scope: :surface, mode: "resolved",
          reason: "Confirmed independently supported publication", recording: recording.effective_recording, expected_head:,
          metadata: { "release_id" => release.id, "source_url" => url, "affected_count" => count })
      end
    end

    private

    def rows(fields, structured, legacy, keys, limit)
      result = fields[structured] || fields.fetch(legacy).to_s.lines.reject(&:blank?).map do |line|
        keys.zip(line.strip.split("|", 3)).to_h
      end
      raise Error, "Enter a complete, bounded ordered program and credit" unless (1..limit).cover?(result.size)

      result
    end

    def distinct_urls?(rows)
      urls = rows.pluck("url").compact
      urls.uniq.size == urls.size
    end

    def optional_url(value)
      checked_url(value) if value.present?
    end

    def text(value)
      result = value.to_s.strip
      raise Error, "Enter a title or exact credited name" unless result.present? && result.length <= 250

      result
    end

    def checked_url(value)
      uri = URI.parse(value.to_s.strip)
      unless uri.is_a?(URI::HTTPS) && uri.host.present? && uri.userinfo.nil? && uri.to_s.length <= 255
        raise Error, "Use a public HTTPS URL for each source identity"
      end
      uri.host = uri.host.downcase
      uri.fragment = nil
      if uri.host == "open.spotify.com" && uri.path.match?(%r{\A/(artist|album|track)/[a-zA-Z0-9]{22}/?\z})
        uri.query = nil
        uri.path = uri.path.delete_suffix("/")
      end
      uri.to_s
    rescue URI::InvalidURIError
      raise Error, "Use a public HTTPS URL for each source identity"
    end

    def key(kind, source)
      uri = URI.parse(source)
      if uri.host == "musicbrainz.org"
        entity = kind == "song" ? "work" : kind
        id = uri.path[%r{\A/#{entity}/([^/]+)/?\z}, 1]
        return { provider: "musicbrainz", external_id: id } if Clients::Musicbrainz::MBID.match?(id.to_s)
      end
      if %w[music.apple.com itunes.apple.com].include?(uri.host)
        id = case kind
        when "artist" then uri.path[%r{/artist/(?:[^/]+/)?(?:id)?(\d+)/?\z}, 1]
        when "recording" then URI.decode_www_form(uri.query.to_s).to_h["i"]
        when "release" then uri.path[%r{/album/(?:[^/]+/)?(?:id)?(\d+)/?\z}, 1]
        end
        return { provider: "apple", external_id: id } if id.to_s.match?(/\A\d{1,18}\z/)
      end
      expected = { "artist" => "artist", "recording" => "track", "release" => type == "standalone" ? "track" : "album" }[kind]
      if uri.host == "open.spotify.com"
        match = %r{\A/#{expected}/([a-zA-Z0-9]{22})\z}.match(uri.path)
        raise Error, "Use a Spotify #{expected} URL for this entity" unless match

        { provider: "spotify", external_id: match[1] }
      else
        { provider: "url", external_id: source }
      end
    end

    def target!(kind, row, field, artists: nil)
      known = ExternalIdentity.resolve(entity_kind: kind, **key(kind, row["url"])) if row["url"]
      if (id = row["#{kind}_id"])
        selection = self.class.matches(kind, row.fetch(field)).find_by(id:)
        raise Error, "Choose an existing #{kind} matching the reviewed #{field}" unless selection
        if known && known != selection
          raise Error, "The #{kind} identity URL conflicts with the selected Muzeum #{kind.humanize}"
        end
        known = selection
      end

      if known
        if artists && (artists.any?(&:nil?) || known.artists.pluck(:id) != artists.map(&:id))
          raise Error, "The verified #{kind} has a conflicting artist credit"
        end
        return known
      end

      model = CatalogExternalIdentity::TARGETS.fetch(kind)
      name_or_title = Arel::Nodes::NamedFunction.new("LOWER", [ model.arel_table[field] ])
      possible = model.where(name_or_title.eq(row.fetch(field).downcase))
        .or(model.where(id: Names.exact_ids(model, row.fetch(field))))
      if artists
        # A title shared with an unrelated, credited artist is insufficient.
        # Entries with an unknown credit remain plausible duplicate leads.
        ids = artists.compact.map(&:id)
        possible = possible.left_joins(:artists).where(artists: { id: [ nil, *ids ] })
      end
      if possible.exists?
        message = kind == "artist" ? "Choose the existing Muzeum Artist or verify the credited identity" :
          "A possible existing #{kind} needs identity review"
        raise Error, message
      end

      nil
    end

    def associate(entity, row, time)
      return unless row["url"]

      kind = CatalogExternalIdentity::TARGETS.key(entity.class)
      ExternalIdentity.associate!(entity:, **key(kind, row.fetch("url")), evidence: {
        "source_url" => row.fetch("url"), "retrieved_at" => time.iso8601,
        "assertions" => row, "method" => "listener_checked_publication"
      })
    end

    def attach_credits(entity, artists, model, association)
      artists.each.with_index(1) { |artist, position| model.create!(artist:, position:, association => entity) }
    end

    def create_release!(artists, now)
      year, month, day = date.split("-").map(&:to_i)
      Release.create!(title:, primary_type: type, release_year: year, release_month: month, release_day: day).tap do |release|
        attach_credits(release, artists, ReleaseArtist, :release)
        associate(release, { "url" => url, "title" => title, "date" => date }, now)
      end
    end

    def verify_program!(release, recordings, now, research)
      if release.catalog_verified_at?
        ids = release.catalog_track_slots.base_sequence.order(:medium, :position).pluck(:recording_id)
        raise Error, "The reviewed program differs from the verified catalog edition" unless ids == recordings.map(&:id)

        return
      end

      tracks.zip(recordings).each.with_index(1) do |(track, recording), position|
        release.catalog_track_slots.create!(recording:, medium: 1, position:, title: track["title"],
          duration_ms: track["duration_ms"], source_artist_credit: credits)
      end
      import = CatalogImport.create!(kind: "independent_publication", entity_id: release.id, state: "imported", due_at: now)
      CatalogRevision.create!(catalog_import: import, entity_type: "Release", entity_id: release.id, evidence: {
        "source_url" => url, "retrieved_at" => now.iso8601, "method" => "listener_checked_publication",
        "source_edition_date" => date, "publication_type" => type, "artist_credit" => credits,
        "ordered_program" => tracks, "outstanding_identity_research" => research
      })
      release.update!(catalog_verified_at: now)
    end

    def song_target!(track, head, artists)
      known = ExternalIdentity.resolve(entity_kind: "song", **key("song", track["song_url"])) if track["song_url"]
      caption = credits.zip(artists).map { |credit, artist| artist&.name || credit.fetch("name") }.join(", ")
      matches = self.class.matches("song", track.fetch("title")).where("LOWER(artist_credit) = ?", caption.downcase)
      if (id = track["song_id"])
        chosen = matches.find_by(id:)
        raise Error, "Choose a Song matching the reviewed title and artist credits" unless chosen
        raise Error, "The Song identity URL conflicts with the selected Muzeum Song" if known && known != chosen

        known ||= chosen
      end
      if head
        raise Error, "The selected Song conflicts with the Recording’s established Song decision" if known && known != head.song

        return head.song
      end
      if known && !matches.exists?(id: known.id)
        raise Error, "The verified Song has a conflicting title or artist credit"
      end
      raise Error, "Choose the existing Muzeum Song before creating another identity" if !known && matches.exists?

      known
    end

    def ensure_song!(recording, listener, artists, plan)
      return if plan[:song_head]

      song = plan[:song] || Song.create!(title: recording.title, artist_credit: artists.map(&:name).join(", "))
      SongRecordingDecision.record!(listener:, song:, recording:, expected_head: nil, reason: "Verified publication and recording")
    end
  end
end
