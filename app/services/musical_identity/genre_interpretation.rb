module MusicalIdentity
  class GenreInterpretation
    VERSION = "musicbrainz-guide-2".freeze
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
        weights.each { |color, weight| scores[color] = [ scores[color], count * weight ].max }
        { "term" => term, "votes" => count, "source" => origin, "weights" => weights, "rationale" => rationale }
      end
      order = Palette::COLORS.keys
      ranked = scores.sort_by { |color, support| [ -support, order.index(color) ] }
      colors, outcome, reason = select_palette(ranked)
      { "rule_version" => VERSION, "colors" => colors, "outcome" => outcome,
        "selection_reason" => reason, "scores" => ranked.to_h, "terms" => observed }
    end

    def self.select_palette(ranked)
      first, second, third = ranked.map(&:last)
      return [ [], "insufficient", "No affinity has enough positive support." ] if first.to_i < 6

      primary = ranked.first.first
      if second.to_i * 2 < first
        return [ [ primary ], "assigned", "One affinity has clearly stronger support." ]
      end
      if third.to_i * 4 < second * 3
        return [ ranked.first(Palette::MAX_COLORS).map(&:first), "assigned", "Two defining affinities stand apart from the remaining evidence." ]
      end
      if second * 4 < first * 3
        return [ [ primary ], "assigned", "The primary affinity stands out, while the next affinities are too close to select a secondary." ]
      end

      [ [], "ambiguous", "Three or more similarly supported affinities leave the defining palette unclear." ]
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
