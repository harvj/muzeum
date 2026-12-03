module Musicbrainz
  class ReleaseSeed
    EDITOR = "https://musicbrainz.org/release/add".freeze
    FORMATS = [ "Digital Media", "CD", "Vinyl", "Cassette" ].freeze
    TYPES = %w[Album Single EP].freeze
    MAX_TRACKS = 50

    attr_reader :fields, :errors, :tracks

    def initialize(attributes)
      @fields = attributes.stringify_keys.transform_values { |value| value.to_s.strip }
      @fields["additional_credits"] = attributes.with_indifferent_access["additional_credits"].to_s if @fields.key?("additional_credits")
      @errors = []
      validate_release
      @additional_credits = parse_credits
      @tracks = parse_tracks
    end

    def credited_artist
      fields["artist"] + @additional_credits.map { |credit| credit.fetch(:join_phrase) + credit.fetch(:name) }.join
    end

    def parameters(return_url:)
      raise ArgumentError, errors.join(" ") if errors.any?

      seed = {
        "name" => fields.fetch("title"),
        "type" => fields["type"],
        "release_group" => fields["release_group"],
        "mediums.0.format" => fields["format"],
        "edit_note" => [ fields["note"], fields["source"] ].compact_blank.join("\n"),
        "urls.0.url" => fields["source"],
        "redirect_uri" => return_url
      }
      credits = [ { name: fields["artist"], mbid: fields["artist_mbid"] }, *@additional_credits ]
      credits.each_with_index do |credit, index|
        prefix = "artist_credit.names.#{index}"
        seed["#{prefix}.name"] = credit.fetch(:name)
        seed["#{prefix}.artist.name"] = credit.fetch(:name)
        seed["#{prefix}.mbid"] = credit[:mbid]
        seed["#{prefix}.join_phrase"] = credits[index + 1]&.fetch(:join_phrase)
      end
      date = fields["date"].to_s.split("-")
      %w[year month day].zip(date).each { |part, value| seed["events.0.date.#{part}"] = value }
      tracks.each_with_index do |track, index|
        prefix = "mediums.0.track.#{index}"
        seed["#{prefix}.number"] = (index + 1).to_s
        seed["#{prefix}.name"] = track.fetch(:title)
        seed["#{prefix}.length"] = track[:duration]
        seed["#{prefix}.recording"] = track[:recording]
      end
      seed.compact_blank
    end

    def self.edition_fingerprint(edition)
      Digest::SHA256.hexdigest(edition.data.to_json)
    end

    def publication_conflicts(edition)
      data = edition.data
      conflicts = []
      credited_title = "#{fields['artist']} - #{data['title']}"
      unless same_text?(fields["title"], data["title"]) || same_text?(fields["title"], credited_title)
        conflicts << "release title"
      end
      credits = Array(data["artist-credit"])
      expected = [ { name: fields["artist"], mbid: fields["artist_mbid"] }, *@additional_credits ]
      matching_credits = credits.size == expected.size && expected.zip(credits).each_with_index.all? do |(credit, actual), index|
        join_phrase = expected[index + 1]&.fetch(:join_phrase).to_s
        same_artist = credit[:mbid].present? ? credit[:mbid] == actual.dig("artist", "id") : same_text?(credit.fetch(:name), actual["name"])
        same_artist && join_phrase == actual["joinphrase"].to_s
      end
      conflicts << "artist credits" unless matching_credits
      conflicts << "publication date" if fields["date"].present? && fields["date"] != data["date"]
      if fields["type"].present? && fields["type"] != data.dig("release-group", "primary-type")
        conflicts << "publication type"
      end
      if fields["release_group"].present? && fields["release_group"] != data.dig("release-group", "id")
        conflicts << "release group"
      end
      media = Array(data["media"])
      if media.size != 1 || (fields["format"].present? && fields["format"] != media.first["format"])
        conflicts << "medium format or layout"
      end
      matching_tracks = tracks.size == edition.slots.size && tracks.zip(edition.slots).all? do |track, slot|
        seconds = track[:duration]&.split(":")&.map(&:to_i)
        length = slot[:duration_ms]
        EditorialTitle.match?(track[:title], slot[:title], publication: data["title"]) &&
          (track[:recording].blank? || track[:recording] == slot[:source_recording_mbid]) &&
          (!seconds || (length && (length - 1000 * (seconds.first * 60 + seconds.last)).abs < 1000))
      end
      conflicts << "ordered tracks, durations, or recording identifiers" unless matching_tracks
      conflicts
    end

    private

    def same_text?(first, second)
      first.to_s.unicode_normalize.squish.casecmp?(second.to_s.unicode_normalize.squish)
    end

    def validate_release
      errors << "Enter the release title and artist." if fields.values_at("title", "artist").any?(&:blank?)
      errors << "Use a supported format and publication type." unless
        (fields["format"].blank? || FORMATS.include?(fields["format"])) && (fields["type"].blank? || TYPES.include?(fields["type"]))
      errors << "Use YYYY, YYYY-MM, or YYYY-MM-DD for a known date." if fields["date"].present? && !EffectiveReleaseDate.new(fields["date"]).iso
      errors << "Use a public HTTPS source URL." if fields["source"].present? && !public_source?
      errors << "Use a MusicBrainz identifier for the artist or release group." if
        fields.values_at("artist_mbid", "release_group").compact_blank.any? { |id| !Clients::Musicbrainz::MBID.match?(id) }
      errors << "Some contribution fields exceed their length limit." if fields.except("tracklist", "source").values.any? { |value| value.length > 1000 }
    end

    def public_source?
      uri = URI.parse(fields.fetch("source"))
      uri.is_a?(URI::HTTPS) && uri.host.present? && uri.userinfo.nil? && uri.port == 443 && fields["source"].length <= 2048
    rescue URI::InvalidURIError
      false
    end

    def parse_tracks
      if fields["tracklist"].to_s.bytesize > 16_000
        errors << "The ordered tracklist exceeds its length limit."
        return []
      end

      lines = fields["tracklist"].to_s.lines.map(&:chomp).reject(&:blank?)
      if lines.empty? || lines.size > MAX_TRACKS
        errors << "Enter an ordered tracklist of 1 to #{MAX_TRACKS} tracks."
        return []
      end

      lines.map.with_index(1) do |line, number|
        title, duration, recording, extra = line.split(" | ", -1).map { |value| value.strip.presence }
        unless title.present? && title.length <= 255 && extra.nil? &&
            (duration.nil? || duration.match?(/\A\d{1,3}:[0-5]\d\z/)) &&
            (recording.nil? || Clients::Musicbrainz::MBID.match?(recording))
          errors << "Check the title, duration, and recording identifier on track #{number}."
        end
        { title:, duration:, recording: }
      end
    end

    def parse_credits
      lines = fields["additional_credits"].to_s.lines.map(&:chomp).reject(&:blank?)
      if lines.size > 10
        errors << "Enter at most 10 additional artist credits."
        return []
      end

      lines.map.with_index(1) do |line, index|
        join_phrase, name, mbid, extra = line.split("|", -1)
        unless join_phrase.present? && name.present? && extra.nil? &&
            (mbid.blank? || Clients::Musicbrainz::MBID.match?(mbid.strip))
          errors << "Check additional artist credit #{index}."
        end
        { name: name.to_s.strip, mbid: mbid.to_s.strip.presence, join_phrase: join_phrase.to_s }
      end
    end
  end
end
