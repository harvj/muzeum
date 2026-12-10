module MusicalIdentity
  module Provisional
    KIND = "artist_musical_identity".freeze
    TYPE = "ArtistMusicalIdentity".freeze
    REVIEW_TYPE = "ArtistMusicalIdentityReview".freeze

    Assignment = Data.define(:revision) do
      def colors = revision.evidence.fetch("colors")
      def provisional? = true
    end

    def self.latest(type, artist_ids)
      return {} if artist_ids.empty?

      CatalogRevision.where(entity_type: type, entity_id: artist_ids)
        .select("DISTINCT ON (entity_id) catalog_revisions.*").order(:entity_id, id: :desc).index_by(&:entity_id)
    end

    def self.mbids(artists)
      associated = CatalogExternalIdentity.where(provider: "musicbrainz", entity_kind: "artist", artist_id: artists.map(&:id))
        .pluck(:artist_id, :external_id).group_by(&:first)
      artists.index_with do |artist|
        ids = [ artist.mbid, *Array(associated[artist.id]).map(&:last) ].uniq
          .select { |id| Clients::Musicbrainz::MBID.match?(id.to_s) }
        ids.first if ids.one?
      end
    end

    def self.assignments(artists)
      revisions = latest(TYPE, artists.map(&:id))
      applicable = artists.select { |artist| revisions[artist.id]&.evidence&.fetch("colors", [])&.present? }
      return {} if applicable.empty?

      reviews = latest(REVIEW_TYPE, applicable.map(&:id))
      mbids(applicable).filter_map do |artist, mbid|
        revision = revisions.fetch(artist.id)
        next if revision.evidence.dig("musicbrainz", "id") != mbid || reviews[artist.id]&.evidence&.fetch("action") == "reject"

        [ [ "Artist", artist.id ], Assignment.new(revision) ]
      end.to_h
    end

    def self.retained(artist, mbid)
      CatalogRevision.where(entity_id: artist.id, entity_type: [ "Artist", TYPE ])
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
        return unless mbids([ artist ])[artist] == source.fetch("id")

        previous = latest(TYPE, [ artist.id ])[artist.id]
        evaluation = GenreInterpretation.call(source).merge("musicbrainz" => source)
        return previous if previous && previous.evidence.slice(*evaluation.keys) == evaluation

        CatalogRevision.create!(entity_type: TYPE, entity_id: artist.id, catalog_import: request,
          evidence: evaluation.merge(provenance))
      end
    end

    def self.review!(artist, user, assignment, action, decision: nil)
      work = CatalogImport.create!(kind: "artist_musical_identity_review", entity_id: artist.id, state: "imported", due_at: Time.current)
      CatalogRevision.create!(entity_type: REVIEW_TYPE, entity_id: artist.id, catalog_import: work,
        evidence: { "action" => action, "actor_id" => user.id, "provisional_revision_id" => assignment.revision.id,
          "decision_id" => decision&.id })
    end

    def self.schedule_new(artist)
      return unless ENV["MUZEUM_PROVISIONAL_ARTIST_COLORS"] == "1" && mbids([ artist ])[artist]
      return if CatalogImport.latest(KIND, artist.id)

      CatalogImport.request!(KIND, artist.id).dispatch
    end
  end
end
