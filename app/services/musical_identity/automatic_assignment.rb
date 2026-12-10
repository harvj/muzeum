module MusicalIdentity
  module AutomaticAssignment
    KIND = "artist_musical_identity".freeze
    TYPE = "ArtistMusicalIdentity".freeze
    ACQUISITION_KIND = "artist_musical_identity_evidence".freeze
    EVIDENCE_TYPE = "ArtistMusicalIdentityEvidence".freeze
    LEGACY_REVIEW_TYPE = "ArtistMusicalIdentityReview".freeze

    Assignment = Data.define(:revision) do
      def effective_colors = revision.evidence.fetch("colors").first(Palette::MAX_COLORS)
      alias colors effective_colors
      def personal? = false
      def neutral? = false
    end

    def self.latest(type, artist_ids)
      return {} if artist_ids.empty?

      CatalogRevision.where(entity_type: type, entity_id: artist_ids)
        .select("DISTINCT ON (entity_id) catalog_revisions.*").order(:entity_id, id: :desc).index_by(&:entity_id)
    end

    def self.identity_ids(artists)
      associated = CatalogExternalIdentity.where(provider: "musicbrainz", entity_kind: "artist", artist_id: artists.map(&:id))
        .pluck(:artist_id, :external_id).group_by(&:first)
      artists.index_with do |artist|
        [ artist.mbid, *Array(associated[artist.id]).map(&:last) ].uniq
          .select { |id| Clients::Musicbrainz::MBID.match?(id.to_s) }
      end
    end

    def self.mbids(artists)
      identity_ids(artists).transform_values { |ids| ids.first if ids.one? }
    end

    def self.shared_assignments(artists, decisions)
      return decisions if artists.empty?

      ids = artists.map(&:id)
      revisions = CatalogRevision.where(entity_type: [ TYPE, ArtistReset::TYPE ], entity_id: ids)
        .select("DISTINCT ON (entity_type, entity_id) catalog_revisions.*").order(:entity_type, :entity_id, id: :desc)
        .group_by(&:entity_type)
      updates = revisions.fetch(TYPE, []).index_by(&:entity_id)
      resets = ArtistReset.active_revisions(revisions.fetch(ArtistReset::TYPE, []).index_by(&:entity_id))
      relevant = artists.select { |artist| updates.key?(artist.id) || resets.key?(artist.id) }
      return decisions if relevant.empty?

      rejections = legacy_rejections(relevant.map(&:id)).to_set
      mbids(relevant).each do |artist, mbid|
        key = [ "Artist", artist.id ]
        reset = resets[artist.id]
        if reset
          original = reset.evidence["superseded_shared_decision_id"]
          next if decisions[key] && decisions[key].id != original

          decisions.delete(key)
        else
          next if decisions.key?(key) || rejections.include?(artist.id)
        end

        revision = [ updates[artist.id], reset ].compact.max_by(&:id)
        next unless revision && revision.evidence["colors"].present? && mbid
        next unless revision.evidence.dig("musicbrainz", "id") == mbid

        decisions[key] = Assignment.new(revision)
      end
      decisions
    end

    def self.shared_head(artist, decision)
      reset = ArtistReset.active([ artist.id ])[artist.id]
      reset ? "#{decision&.id}:reset-#{reset.id}" : decision&.id
    end

    def self.retained(artist, mbid)
      CatalogRevision.where(entity_id: artist.id, entity_type: [ "Artist", TYPE, EVIDENCE_TYPE, ArtistReset::TYPE ])
        .where("evidence -> 'musicbrainz' ->> 'id' = ?", mbid)
        .where("jsonb_typeof(evidence -> 'musicbrainz' -> 'genres') = 'array' OR jsonb_typeof(evidence -> 'musicbrainz' -> 'tags') = 'array'")
        .order(id: :desc).first
    end

    def self.metadata(data, mbid)
      return unless data.is_a?(Hash) && data["id"] == mbid

      data.slice("genres", "tags").select { |_, value| value.is_a?(Array) }.presence&.merge("id" => mbid)
    end

    def self.record!(artist, request, source, provenance:)
      artist.with_lock do
        return if deliberate?(artist)
        return unless mbids([ artist ])[artist] == source.fetch("id")

        previous = latest(TYPE, [ artist.id ])[artist.id]
        evaluation = GenreInterpretation.call(source).merge("musicbrainz" => source)
        return previous if previous && previous.evidence.slice(*evaluation.keys) == evaluation

        CatalogRevision.create!(entity_type: TYPE, entity_id: artist.id, catalog_import: request,
          evidence: evaluation.merge(provenance))
      end
    end

    # A rejection recorded by rc.1 remains a deliberate choice to leave the Artist neutral.
    def self.legacy_rejections(artist_ids)
      latest(LEGACY_REVIEW_TYPE, artist_ids).filter_map do |id, revision|
        id if revision.evidence["action"] == "reject"
      end
    end

    def self.deliberate?(artist)
      decision = MusicalIdentityDecision.latest_for([ artist ])[[ "Artist", artist.id ]]
      reset = ArtistReset.active([ artist.id ])[artist.id]
      return decision.present? && decision.id != reset.evidence["superseded_shared_decision_id"] if reset

      decision.present? || legacy_rejections([ artist.id ]).any?
    end

    def self.schedule_new(artist)
      return unless ENV["MUZEUM_AUTOMATIC_ARTIST_COLORS"] == "1" || ArtistReset.activated?
      return unless mbids([ artist ])[artist]
      return if CatalogImport.latest(KIND, artist.id)

      CatalogImport.request!(KIND, artist.id).dispatch
    end
  end
end
