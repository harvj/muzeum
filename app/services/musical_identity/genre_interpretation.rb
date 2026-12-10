module MusicalIdentity
  class GenreInterpretation
    VERSION = "musicbrainz-guide-3".freeze
    RULES = File.readlines(Rails.root.join("config/musical_identity/genres-v2.tsv"), chomp: true).drop(1).to_h do |line|
      term, weights, rationale = line.split("\t", 3)
      weights = weights.split(",").to_h do |pair|
        color, weight = pair.split(":")
        Palette::COLORS.fetch(color)
        [ color, Integer(weight) ]
      end
      [ term, [ weights.freeze, rationale.freeze ].freeze ]
    end.freeze

    def self.normalize(name)
      name.to_s.unicode_normalize(:nfkc).downcase.tr("‐‑‒–—", "-----").squish
    end

    def self.call(metadata)
      scores = Hash.new(0)
      terms = evidence_terms(metadata)
      observed = terms.filter_map do |term, count, origin|
        next if count <= 0

        weights, rationale = RULES.fetch(term, [ {}, "No reviewed Guide affinity" ])
        # Keep correlated style labels from outvoting another tradition by sheer
        # number. The strongest term establishes each color's support.
        weights.each { |color, weight| scores[color] = [ scores[color], count * weight ].max if weight.positive? }
        { "term" => term, "votes" => count, "source" => origin, "weights" => weights, "rationale" => rationale }
      end
      order = Palette::COLORS.keys
      ranked = scores.sort_by { |color, support| [ -support, order.index(color) ] }
      colors, outcome, reason = select_palette(ranked)
      ties = ranked.group_by(&:last).values.select do |group|
        group.size > 1 && group.first.last >= ranked[colors.size - 1].last
      end.map { |group| group.map(&:first) }
      { "rule_version" => VERSION, "colors" => colors, "outcome" => outcome,
        "selection_reason" => reason, "scores" => ranked.to_h, "ties" => ties, "terms" => observed }
    end

    def self.select_palette(ranked)
      return [ [], "insufficient", "No positive votes for a reviewed Guide affinity." ] if ranked.empty?

      first, second = ranked.map(&:last)
      return [ [ ranked.first.first ], "assigned", "The strongest affinity is supported; no other reaches half of its score." ] if second.to_i * 2 < first

      [ ranked.first(Palette::MAX_COLORS).map(&:first), "assigned",
        "The strongest affinities are supported. Tied scores follow Guide order." ]
    end
    private_class_method :select_palette

    def self.evidence_terms(metadata)
      genres = counts(metadata["genres"])
      tags = counts(metadata["tags"]).select { |name, _| RULES.key?(name) }
      (genres.keys | tags.keys).sort.map do |name|
        if genres.key?(name)
          [ name, genres.fetch(name), "genre" ]
        else
          [ name, tags.fetch(name), "tag" ]
        end
      end
    end
    private_class_method :evidence_terms

    def self.counts(rows)
      Array(rows).grep(Hash).each_with_object({}) do |row, counts|
        name = normalize(row["name"])
        count = row["count"]
        next if name.empty? || !count.is_a?(Integer)

        counts[name] = [ counts.fetch(name, count), count ].max
      end
    end
    private_class_method :counts
  end
end
