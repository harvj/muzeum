module CanonicalCatalog
  # Call after the provider or listener review has verified the identity evidence.
  # A name match can suggest a review but is never an association key.
  class ExternalIdentity
    Conflict = Class.new(StandardError)

    def self.resolve(provider:, entity_kind:, external_id:)
      key = identity_key(provider, entity_kind, external_id)
      association = CatalogExternalIdentity.find_by(key)
      legacy = musicbrainz_identity(key)
      if association && legacy && association.entity != legacy
        raise Conflict, "The verified identifier conflicts with an established catalog identity"
      end

      association&.entity || legacy
    end

    def self.musicbrainz_targets(kind, ids)
      ids = ids.select { |id| Clients::Musicbrainz::MBID.match?(id.to_s) }.uniq
      return {} if ids.empty?

      legacy = case kind
      when "artist"
        Artist.where(mbid: ids).pluck(:mbid, :id).to_h
      when "recording"
        Recording.where(mbid: ids).pluck(:mbid, :id).to_h
          .merge(RecordingSourceDecision.heads(ids).transform_values(&:recording_id))
      else
        raise ArgumentError, "Unsupported candidate identity kind"
      end
      associations = CatalogExternalIdentity.where(provider: "musicbrainz", entity_kind: kind, external_id: ids)
        .pluck(:external_id, "#{kind}_id").to_h
      legacy.merge(associations) do |_, canonical, associated|
        raise Conflict, "A provider candidate has conflicting canonical identities" unless canonical == associated

        canonical
      end
    end

    def self.associate!(entity:, provider:, external_id:, evidence:)
      entity_kind = CatalogExternalIdentity::TARGETS.key(entity.class)
      raise ArgumentError, "Expected a persisted canonical entity" unless entity_kind && entity.persisted?

      key = identity_key(provider, entity_kind, external_id)
      validate_evidence!(evidence)
      CatalogExternalIdentity.transaction do
        # Legacy MBID resolution and source decisions share this catalog lock.
        RecordingSourceDecision.lock!
        existing = resolve(**key)
        if existing && existing != entity
          raise Conflict, "Review the conflicting catalog identities before associating this identifier"
        end

        CatalogExternalIdentity.create_or_find_by!(key) do |row|
          row.public_send("#{entity_kind}=", entity)
          row.evidence = evidence
        end
      end
    end

    # Provider adapters supply checked shared identifiers, never title or duration matches.
    def self.enrich!(provider:, entity_kind:, external_id:, corroborating:, evidence:)
      raise Conflict, "A verified identity reference is required" if corroborating.empty?

      CatalogExternalIdentity.transaction do
        RecordingSourceDecision.lock!
        targets = corroborating.map { |reference| resolve(entity_kind:, **reference) }
        if targets.any?(&:nil?) || targets.uniq.size != 1
          raise Conflict, "Review competing or unestablished identity evidence"
        end

        associate!(entity: targets.first, provider:, external_id:,
          evidence: evidence.merge("corroborating" => corroborating))
      end
    end

    def self.identity_key(provider, entity_kind, external_id)
      kind = entity_kind.to_s
      provider = provider.to_s
      id = external_id.to_s.strip
      unless CatalogExternalIdentity::TARGETS.key?(kind) && provider.match?(/\A[a-z][a-z0-9_-]{0,39}\z/) && id.present? && id.length <= 255
        raise ArgumentError, "Expected an identified provider entity"
      end

      id = Store.mbid!(id) if provider == "musicbrainz"
      { provider:, entity_kind: kind, external_id: id }
    end
    private_class_method :identity_key

    def self.musicbrainz_identity(key)
      return unless key.fetch(:provider) == "musicbrainz"

      id = key.fetch(:external_id)
      case key.fetch(:entity_kind)
      when "artist" then Artist.find_by(mbid: id)
      when "recording" then RecordingSourceDecision.resolve_source(id)
      when "release" then Release.find_by(ingested_from_release_mbid: id)
      end
    end
    private_class_method :musicbrainz_identity

    def self.validate_evidence!(evidence)
      source = URI.parse(evidence.fetch("source_url"))
      time = Time.iso8601(evidence.fetch("retrieved_at"))
      if !source.is_a?(URI::HTTPS) || source.host.blank? || source.userinfo.present? || time.future? ||
          !evidence["assertions"].is_a?(Hash) || evidence["assertions"].empty?
        raise ArgumentError, "Expected attributable, dated identity evidence"
      end
    rescue KeyError, TypeError, URI::InvalidURIError
      raise ArgumentError, "Expected attributable, dated identity evidence"
    end
    private_class_method :validate_evidence!
  end
end
