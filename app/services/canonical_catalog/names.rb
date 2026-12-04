module CanonicalCatalog
  class Names
    TYPES = { Artist => "ArtistName", Song => "SongName", Recording => "RecordingName", Release => "ReleaseName" }.freeze
    LOCALE = /\A[a-z]{2,3}(?:-[A-Za-z0-9]{2,8})*\z/
    KINDS = %w[original published_translation romanization alternate].freeze

    def self.original(entity)
      entity.is_a?(Artist) ? entity.name : entity.title
    end

    def self.revisions(model, ids = nil)
      scope = CatalogRevision.where(entity_type: TYPES.fetch(model))
      ids ? scope.where(entity_id: ids) : scope
    end

    def self.search_ids(model, pattern)
      revisions(model).where("evidence->>'name' ILIKE ?", pattern).select(:entity_id)
    end

    def self.exact_ids(model, name)
      revisions(model).where("LOWER(evidence->>'name') = ?", name.to_s.strip.downcase).select(:entity_id)
    end

    def self.load(entries, listener: nil)
      entries.compact.uniq.group_by(&:class).each_with_object({}) do |(model, group), result|
        next unless TYPES.key?(model)

        rows = revisions(model, group.map(&:id)).order(:id).group_by(&:entity_id)
        group.each do |entity|
          result[[ model, entity.id ]] = new(entity, rows.fetch(entity.id, []), listener:)
        end
      end
    end

    def self.append!(entity, listener:, name:, locale:, kind:, source_url:, prefer:)
      name = name.to_s.strip.unicode_normalize
      locale = locale.to_s.strip.downcase
      raise ArgumentError, "Enter a name up to 250 characters" unless name.present? && name.length <= 250
      raise ArgumentError, "Enter a language code such as en or ja" unless LOCALE.match?(locale)
      raise ArgumentError, "Choose the kind of name supported by the source" unless kind.in?(KINDS)
      uri = URI.parse(source_url.to_s.strip)
      unless uri.is_a?(URI::HTTPS) && uri.host.present? && uri.userinfo.nil? && uri.to_s.bytesize <= 512
        raise ArgumentError, "Enter a public HTTPS source for the name"
      end

      entity.with_lock do
        write!(entity, "name" => name, "locale" => locale, "kind" => kind, "source_url" => uri.to_s,
          "method" => "listener_verified", "listener_id" => listener.id, "preferred" => prefer)
      end
    rescue URI::InvalidURIError
      raise ArgumentError, "Enter a public HTTPS source for the name"
    end

    def self.prefer!(entity, listener:, name:)
      entity.with_lock do
        options = load([ entity ], listener:).fetch([ entity.class, entity.id ]).options
        raise ArgumentError, "Choose an established name" unless options.include?(name)

        write!(entity, "preferred_name" => name, "listener_id" => listener.id, "method" => "listener_preference")
      end
    end

    def self.retain_provider_aliases!(entity, aliases, source_url:)
      aliases = Array(aliases).grep(Hash).filter_map do |row|
        name = row["name"].to_s.strip
        next if name.blank? || name.length > 250 || row["type"].to_s.casecmp?("Search hint")

        row.slice("name", "locale", "primary", "type", "sort-name")
      end
      return if aliases.empty?

      entity.with_lock do
        existing = revisions(entity.class, entity.id).pluck(:evidence)
        aliases.each do |row|
          next if existing.any? { |evidence| evidence["source_url"] == source_url && evidence["provider_alias"] == row }

          write!(entity, "name" => row.fetch("name"), "locale" => row["locale"], "kind" => "alternate",
            "source_url" => source_url, "method" => "musicbrainz", "provider_alias" => row)
        end
      end
    end

    def self.write!(entity, evidence)
      time = Time.current
      work = CatalogImport.create!(kind: "canonical_name", entity_id: entity.id, due_at: time, state: "imported")
      CatalogRevision.create!(catalog_import: work, entity_type: TYPES.fetch(entity.class), entity_id: entity.id,
        evidence: evidence.merge("recorded_at" => time.iso8601))
    end
    private_class_method :write!

    attr_reader :options, :primary, :subtitle, :assertions

    def preferred?
      @preferred
    end

    def initialize(entity, revisions, listener:)
      original = self.class.original(entity)
      rows = revisions.map(&:evidence)
      @assertions = rows.select { |row| row["name"].present? }.uniq { |row| row.values_at("name", "locale", "kind", "source_url") }
      @options = ([ original ] + assertions.pluck("name")).uniq
      preference = rows.reverse_each.find do |row|
        listener && row["listener_id"] == listener.id && (row["preferred"] || row["preferred_name"])
      end
      english = assertions.select { |row| row["locale"].to_s.downcase.split("-").first == "en" }
        .find { |row| row["kind"] != "romanization" || entity.is_a?(Artist) }
      @preferred = preference.present? || english.present?
      @primary = preference&.fetch("preferred_name", nil) || preference&.fetch("name", nil) || english&.fetch("name", nil) || original
      native = assertions.find { |row| row["kind"] == "original" }&.fetch("name", nil) || original
      @subtitle = native unless native.to_s.unicode_normalize == primary.to_s.unicode_normalize
    end
  end
end
