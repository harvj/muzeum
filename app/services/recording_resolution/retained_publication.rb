module RecordingResolution
  class RetainedPublication
    MAX_ASSESSMENTS = 8

    def self.for(surface, identity)
      group = identity[:release_group_mbid]
      return {} unless Clients::Musicbrainz::MBID.match?(group.to_s) && surface.album.present?

      surfaces = Surface.where(artist: surface.artist, album: surface.album).where.not(id: surface.id)
      groups = Group.where(surface_id: surfaces.select(:id))
      entries = Assessment.where(group_id: groups.select(:id))
        .where("evidence @> ?", { construction_editions: [ { "release-group" => { id: group } } ] }.to_json)
        .order(id: :desc).limit(MAX_ASSESSMENTS).pluck(:evidence)

      editions = {}
      requests = []
      entries.each do |evidence|
        verified = ReleaseProvenance.editions(evidence).select do |edition|
          data = edition.data
          data.dig("release-group", "id") == group && CanonicalCatalog::Edition.publication_state(data) == :eligible
        end
        verified.each { |edition| editions[edition.data.fetch("id")] ||= edition.data }
        endpoints = verified.map { |edition| "/ws/2/release/#{edition.data.fetch('id')}" }
        requests.concat((Array(evidence["requests"]) + Array(evidence["reused_publication_requests"])).select do |request|
          request["provider"] == "musicbrainz" && endpoints.include?(request["endpoint"])
        end)
      end
      return {} if editions.empty?

      { "construction_editions" => editions.values, "reused_publication_requests" => requests.uniq }
    end

    def self.merge(evidence, retained)
      return evidence if retained.empty?

      evidence.merge(
        "construction_editions" => (Array(evidence["construction_editions"]) + retained.fetch("construction_editions")).uniq { |edition| edition["id"] },
        "reused_publication_requests" => (Array(evidence["reused_publication_requests"]) + retained.fetch("reused_publication_requests")).uniq
      )
    end
  end
end
