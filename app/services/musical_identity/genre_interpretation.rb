module MusicalIdentity
  class GenreInterpretation
    VERSION = "musicbrainz-guide-1".freeze
    RULES = File.readlines(Rails.root.join("config/musical_identity/genres-v1.tsv"), chomp: true).drop(1).to_h do |line|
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
      strongest = ranked.first&.last.to_i
      candidates = ranked.select { |_, support| support * 2 >= strongest }
      outcome = if strongest < 6
        "insufficient"
      elsif candidates.size > 3
        "ambiguous"
      else
        "provisional"
      end
      { "rule_version" => VERSION, "colors" => outcome == "provisional" ? candidates.map(&:first) : [],
        "outcome" => outcome, "scores" => ranked.to_h, "terms" => observed }
    end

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
