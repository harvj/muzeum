module RecordingResolution
  class DashboardRecommendations
    VERSION = "resolution-priority-1".freeze
    LIMIT = 12
    NO_MATCH_DATE = Time.utc(1970).freeze
    MATCH_FIELDS = { Artist => [ "artist", :name ], Release => [ "album", :title ],
      Song => [ "track", :title ], Recording => [ "track", :title ] }.freeze

    def initialize(candidates)
      @candidates = candidates
      @now = Time.current
      @matches = MATCH_FIELDS.to_h { |model, (key, column)| [ model, matches_for(model, key, column) ] }
    end

    def rank
      @candidates.filter_map { |row| recommendation(row) }
        .sort_by { |row| [ -row.fetch("score"), -row.fetch("plays"), row.fetch("observation_id") ] }
        .first(LIMIT)
    end

    private

    def matches_for(model, key, column)
      names = @candidates.map { |row| normalized(row[key]) }.reject(&:empty?).uniq
      return {} if names.empty?

      original = Arel::Nodes::NamedFunction.new("LOWER", [ Arel::Nodes::NamedFunction.new("BTRIM", [ model.arel_table[column] ]) ])
      timestamp = model == Release ? :catalog_verified_at : :updated_at
      rows = model.where(original.in(names)).pluck(original, :id, timestamp)
      revisions = CanonicalCatalog::Names.revisions(model).where("LOWER(BTRIM(evidence->>'name')) IN (?)", names)
      aliases = revisions.pluck(Arel.sql("LOWER(BTRIM(evidence->>'name'))"), :entity_id, :created_at)
      ids = (rows + aliases).map(&:second).uniq
      updated = CatalogRevision.where(entity_type: model.name, entity_id: ids)
        .group(:entity_id).maximum(:created_at)
      (rows + aliases).group_by(&:first).transform_values do |matches|
        matches.map { |_, id, date| [ date, updated[id], NO_MATCH_DATE ].compact.max }.max
      end
    end

    def normalized(name)
      name.to_s.strip.downcase
    end

    def recommendation(row)
      state = row["investigation_state"]
      return if state.in?(CatalogImport::ACTIVE)

      known = MATCH_FIELDS.filter_map { |model, (key, _)| @matches[model][normalized(row[key])] }
      established = @matches[Release].key?(normalized(row["album"]))
      related_resolved = row["related_resolved"].to_i
      related_pending = [ row["related_pending"].to_i - 1, 0 ].max
      retained = row["has_candidate"] && !state.in?(%w[failed incomplete])
      previous = [ row["investigated_at"], row["assessment_at"] ].compact.max
      new_evidence = previous && [ row["related_decision"], *known ].compact.any? { |date| date > previous }
      return if (previous || state) && !retained && !new_evidence

      recent = row["latest_play"] >= @now - 30.days
      plays = row.fetch("pending").to_i
      score = [ plays.bit_length, 9 ].min * 4 + (recent ? 8 : 0) +
        [ related_resolved, 8 ].min * 2 + [ related_pending, 8 ].min +
        (established ? 10 : known.any? ? 4 : 0) + (retained ? 12 : 0) + (new_evidence ? 6 : 0)
      score -= 5 if row["album"].blank? && !retained

      reasons = [ { "key" => "plays", "count" => plays } ]
      reasons << { "key" => "new_evidence" } if new_evidence
      reasons << { "key" => "retained" } if retained
      reasons << { "key" => "related_resolved", "count" => related_resolved } if related_resolved.positive?
      reasons << { "key" => "release" } if established
      reasons << { "key" => "related_pending", "count" => related_pending } if related_pending.positive?
      reasons << { "key" => "recent" } if recent
      reasons << { "key" => "local_names" } if !established && known.any?

      row.slice("observation_id", "artist", "album", "track").merge(
        "plays" => plays, "score" => score, "reasons" => reasons.first(4), "version" => VERSION
      )
    end
  end
end
