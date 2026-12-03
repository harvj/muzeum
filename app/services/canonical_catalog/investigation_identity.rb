module CanonicalCatalog
  class InvestigationIdentity
    SPOTIFY_PATH = { "artist" => "artist", "recording" => "track" }.freeze
    LINK_TYPES = [ "streaming music", "free streaming", "purchase for download" ].freeze

    def self.links(data, kind)
      path = SPOTIFY_PATH.fetch(kind)
      Array(data["relations"]).filter_map do |relation|
        next unless LINK_TYPES.include?(relation["type"])

        url = relation.dig("url", "resource")
        url if url.to_s.match?(%r{\Ahttps://open\.spotify\.com/#{path}/[a-zA-Z0-9]{22}\z})
      end.uniq
    end

    def self.call(evidence, provenance:)
      editions = Array(evidence["construction_editions"])
      publications = evidence.fetch("recording_publications", {}).values.filter_map { |row| row["verified_recording"] }
      recordings = Array(evidence["candidates"]) + [ evidence["verified_recording"] ].compact + publications
      recordings += editions.flat_map { |edition| Array(edition["media"]).flat_map { |medium| Array(medium["tracks"]).filter_map { |track| track["recording"] } } }
      artists = (recordings + editions).flat_map { |entity| Array(entity["artist-credit"]).filter_map { |credit| credit["artist"] } }
      artists += Array(evidence["verified_provider_artists"])
      effects = { "associations" => [], "review_required" => [] }
      { "artist" => artists, "recording" => recordings }.each do |kind, entities|
        entities.select { |entity| entity["spotify_identity_urls"].present? }.group_by { |entity| entity["id"] }.each do |mbid, versions|
          next unless Clients::Musicbrainz::MBID.match?(mbid.to_s)

          urls = versions.flat_map { |entity| Array(entity["spotify_identity_urls"]) }.uniq
          refs = urls.map { |url| { provider: "spotify", external_id: url.split("/").last } }
          ids = refs.pluck(:external_id)
          next unless CatalogExternalIdentity.exists?(provider: "spotify", entity_kind: kind, external_id: ids)

          endpoint = "/ws/2/#{kind}/#{mbid}"
          retrieved = provenance.reverse.find { |entry| entry["endpoint"] == endpoint }&.fetch("retrieved_at", nil)
          next unless retrieved

          row = { "kind" => kind, "mbid" => mbid, "links" => urls }
          begin
            association = ExternalIdentity.enrich!(provider: "musicbrainz", entity_kind: kind, external_id: mbid,
              corroborating: refs, evidence: { "source_url" => "https://musicbrainz.org/#{kind}/#{mbid}",
                "retrieved_at" => retrieved, "assertions" => row })
            effects["associations"] << row.merge("catalog_id" => association.entity.id)
          rescue ExternalIdentity::Conflict
            effects["review_required"] << row
          end
        end
      end
      effects if effects.values.any?(&:present?)
    end
  end
end
