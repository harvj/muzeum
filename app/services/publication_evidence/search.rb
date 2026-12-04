require "http"

module PublicationEvidence
  # Look up one storefront on request. A storefront match is evidence of
  # availability there and supplies a link for review.
  class Search
    ENDPOINT = "https://itunes.apple.com/search".freeze
    STOREFRONT = "US".freeze
    LIMIT = 8

    def self.call(artist:, album:)
      return { "state" => "missing_query" } if artist.blank? || album.blank?

      term = [ artist, album ].join(" ").truncate(200)
      key = [ "publication-evidence-apple-v2", Digest::SHA256.hexdigest(term) ]
      Rails.cache.fetch(key, expires_in: 30.minutes, skip_nil: true) do
        response = HTTP.timeout(connect: 3, read: 4).get(ENDPOINT,
          params: { term:, country: STOREFRONT, media: "music", entity: "album", limit: LIMIT })
        next unless response.status.success?

        data = JSON.parse(response.body.to_s)
        checked = Array(data["results"]).first(LIMIT)
        rows = checked.filter_map do |row|
          next unless row.is_a?(Hash) && row["wrapperType"] == "collection"
          next unless RecordingResolution::DiscoveryTitle.match?(artist, row["artistName"]) &&
            RecordingResolution::DiscoveryTitle.match?(RecordingResolution::DiscoveryTitle.album_base(album),
              RecordingResolution::DiscoveryTitle.album_base(row["collectionName"]))

          url = URI.parse(row["collectionViewUrl"].to_s)
          next unless url.is_a?(URI::HTTPS) && %w[music.apple.com itunes.apple.com].include?(url.host) && url.userinfo.nil?

          { "url" => url.to_s, "artist" => row["artistName"], "title" => row["collectionName"] }
        rescue URI::InvalidURIError
          nil
        end
        { "state" => "checked", "storefront" => STOREFRONT, "retrieved_at" => Time.current.utc.iso8601, "results" => rows.uniq, "checked_count" => checked.size }
      end || { "state" => "unavailable" }
    rescue HTTP::Error, JSON::ParserError, TypeError
      { "state" => "unavailable" }
    end
  end
end
