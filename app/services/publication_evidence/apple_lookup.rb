module PublicationEvidence
  class AppleLookup
    ENDPOINT = "https://itunes.apple.com/lookup".freeze
    ALBUM = %r{\A/([a-z]{2})/album/(?:[^/]+/)?(?:id)?(\d{1,18})/?\z}.freeze

    def self.call(uri)
      match = ALBUM.match(uri.path)
      return unless match

      country, id = match.captures
      response = HTTP.timeout(connect: 2, read: 3).get(ENDPOINT,
        params: { country: country.upcase, id:, entity: "song" })
      return unless response.status.success?

      data = JSON.parse(response.body.to_s)
      return unless data.is_a?(Hash)

      rows = Array(data["results"]).grep(Hash).select { |row| row["collectionId"].to_s == id }
      album = rows.find { |row| row["wrapperType"] == "collection" }
      return unless album

      tracks = rows.select { |row| row["wrapperType"] == "track" && row["kind"] == "song" }
      fields = {
        "title" => album["collectionName"],
        "track_count" => album["trackCount"],
        "date" => album["releaseDate"].to_s[/\A\d{4}-\d{2}-\d{2}(?=T|\z)/]
      }.compact
      artist = album["artistId"].to_s
      if artist.match?(/\A\d{1,18}\z/) && album["artistName"].present? && !album["artistName"].to_s.match?(/[|\r\n]/) &&
          tracks.present? && tracks.all? { |row| row["artistId"].to_s == artist && row["artistName"] == album["artistName"] }
        fields["credits"] = "#{album['artistName']} | https://music.apple.com/#{country}/artist/#{artist}"
      end
      count = album["trackCount"]
      if count.is_a?(Integer) && count.between?(1, CanonicalCatalog::Edition::MAX_TRACKS) &&
          tracks.size == count && tracks.all? { |row| row["discNumber"] == 1 && row["trackNumber"].is_a?(Integer) }
        ordered = tracks.sort_by { |row| row["trackNumber"] }
        if ordered.pluck("trackNumber") == (1..count).to_a && ordered.pluck("trackId").uniq.size == count
          lines = ordered.map { |track| track_line(track, country, id) }
          fields["tracks"] = lines.join("\n") if lines.all?
        end
      end
      fields
    end

    def self.track_line(track, country, album_id)
      identifier = track["trackId"].to_s
      milliseconds = track["trackTimeMillis"]
      title = track["trackName"].to_s
      return unless identifier.match?(/\A\d{1,18}\z/) && milliseconds.is_a?(Integer) &&
        milliseconds >= 1000 && title.present? && !title.match?(/[|\r\n]/)

      seconds, remainder = milliseconds.divmod(1000)
      duration = format("%d:%02d", seconds / 60, seconds % 60)
      duration += format(".%03d", remainder) unless remainder.zero?
      "#{title} | #{duration} | https://music.apple.com/#{country}/album/#{album_id}?i=#{identifier}"
    end
  end
end
