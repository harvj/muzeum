require "http"

module PublicationEvidence
  class Preparation
    # Each network adapter calls its documented, fixed endpoint. The source
    # URL is a parameter, never a server-side request destination.
    EMBEDS = {
      "spotify" => "https://open.spotify.com/oembed",
      "soundcloud" => "https://soundcloud.com/oembed"
    }.freeze

    def self.call(source, context: {})
      uri = URI.parse(source.to_s.strip)
      return unless uri.is_a?(URI::HTTPS) && !uri.host.blank? && uri.userinfo.nil? && uri.port == 443 &&
        source.to_s.bytesize <= 2048

      provider = provider_for(uri.host)
      source_url = uri.to_s
      reviewed = ReviewedRelease.find(source_url)
      return { source_url:, provider:, reviewed: } if reviewed

      return { source_url:, provider:, fields: AppleLookup.call(uri) } if provider == "apple"

      endpoint = EMBEDS[provider]
      return { source_url:, provider: } unless endpoint && publication_path?(provider, uri.path)

      response = HTTP.timeout(connect: 2, read: 3).get(endpoint, params: { url: source_url, format: "json" })
      data = JSON.parse(response.body.to_s) if response.status.success?
      caption = data["title"].to_s.truncate(300).presence if data.is_a?(Hash)
      preparation = { source_url:, provider:, caption:, retrieval_status: caption ? :caption_only : :unavailable }
      if provider == "spotify" && uri.path.start_with?("/album/") && caption
        preparation.merge!(corroborate(caption, context) || {})
      end
      preparation
    rescue URI::InvalidURIError
      nil
    rescue HTTP::Error, JSON::ParserError
      { source_url:, provider: }
    end

    def self.corroborate(caption, context)
      artist, album, track = context.values_at(:artist, :album, :track)
      return { retrieval_status: :missing_context } unless [ artist, album, track ].all?(&:present?)

      title = RecordingResolution::DiscoveryTitle
      return { retrieval_status: :caption_conflict } unless title.match?(title.album_base(caption), title.album_base(album))

      search = Search.call(artist:, album: caption)
      matches = Array(search["results"])
      return { retrieval_status: :apple_unavailable } if search["state"] == "unavailable"
      return { retrieval_status: :apple_no_match, checked_count: search["checked_count"] } if matches.empty?
      return { retrieval_status: :apple_ambiguous } unless matches.one?

      match = matches.first
      fields = AppleLookup.call(URI.parse(match.fetch("url")))
      return { retrieval_status: :apple_incomplete } unless fields && fields.values_at("credits", "tracks").all?(&:present?)
      return { retrieval_status: :apple_incomplete } unless title.match?(title.album_base(fields["title"]), title.album_base(caption)) &&
        title.match?(fields["credits"].split(" | ", 2).first, artist) &&
        fields["tracks"].lines.count { |row| title.match?(row.split(" | ", 2).first, track) } == 1

      { fields:, retrieval_status: :corroborated, evidence_url: match.fetch("url"), corroboration: {
        "provider" => "apple", "publication_url" => match.fetch("url"), "storefront" => search["storefront"],
        "retrieved_at" => Time.current.utc.iso8601, "assertions" => fields
      } }
    rescue HTTP::Error, JSON::ParserError
      nil
    end
    private_class_method :corroborate

    def self.admission_fields(preparation)
      fields = { "source_url" => preparation[:evidence_url] || preparation.fetch(:source_url) }
      return fields.merge(preparation[:fields]) if preparation[:fields]

      reviewed = preparation[:reviewed]
      if reviewed
        tracks = reviewed.fetch("tracklist", "").lines.reject(&:blank?)
        fields.merge("title" => reviewed["title"], "date" => reviewed["date"],
          "type" => reviewed["type"].to_s.downcase, "tracks" => tracks.join, "track_count" => tracks.size)
      elsif preparation[:provider] == "spotify"
        fields.merge("title" => preparation[:caption])
      else
        fields
      end
    end

    def self.provider_for(host)
      case host
      when "open.spotify.com" then "spotify"
      when "soundcloud.com", "www.soundcloud.com" then "soundcloud"
      when "bandcamp.com", /\.bandcamp\.com\z/ then "bandcamp"
      when "music.apple.com", "itunes.apple.com" then "apple"
      else "website"
      end
    end

    def self.publication_path?(provider, path)
      case provider
      when "spotify" then %r{\A/(album|track)/[a-zA-Z0-9]{22}/?\z}.match?(path)
      when "soundcloud" then %r{\A/[^/]+/(sets/)?[^/]+/?\z}.match?(path)
      end
    end
  end
end
