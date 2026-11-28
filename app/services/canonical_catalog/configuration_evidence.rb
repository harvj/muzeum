module CanonicalCatalog
  module ConfigurationEvidence
    module_function

    # Provider editions stay separate; this key identifies the musical program
    # shown in Resolution. Source track IDs, dates and places are provenance.
    def key(edition)
      [ edition.data.dig("release-group", "id"), mix(edition.data), Construction.sequence(edition) ]
    end

    def same_program?(left, right)
      left.data.dig("release-group", "id") == right.data.dig("release-group", "id") &&
        same_sequence?(left.data, left.slots, right.data, right.slots)
    end

    def same_sequence?(left_data, left, right_data, right)
      return false unless mix(left_data) == mix(right_data) && left.size == right.size

      shared, substitutes = left.zip(right).partition do |first, second|
        first[:source_recording_mbid] == second[:source_recording_mbid]
      end
      return true if substitutes.empty?

      shared.any? && substitutes.all? { |first, second| TrackComparison.companion_slots?(first, second) }
    end

    def group(items)
      items.each_with_object([]) do |item, groups|
        matching = groups.find { |members| members.all? { |other| yield item, other } }
        matching ? matching << item : groups << [ item ]
      end
    end

    def content_rating(label)
      case TrackComparison.title_key(label)
      when "clean", "clean version", "clean version edited", "censored" then :clean
      when "explicit", "explicit version", "uncensored" then :explicit
      end
    end

    def mix(data)
      label = data["disambiguation"].to_s.split(/[,;]/).reject { |part| content_rating(part) }.join(", ").strip
      return "Dolby Atmos" if label.match?(/\b(?:dolby\s+)?atmos\b/i)
      return "Surround mix" if label.match?(/\b(?:surround|[57]\.1)\b/i)
      return "Mono" if label.match?(/\bmono\b/i)
      return "Stereo" if label.match?(/\bstereo\b/i)

      label.strip.presence if label.match?(/\b(?:mix(?:es)?|remix(?:es)?)\b/i)
    end
  end
end
