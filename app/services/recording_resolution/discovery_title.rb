module RecordingResolution
  module DiscoveryTitle
    EDITION_SUFFIX = /\s+\((deluxe(?: edition)?|expanded(?: edition)?|(?:\d{1,3}(?:st|nd|rd|th)\s+)?anniversary(?: deluxe)?(?: edition)?|bonus track edition|(?:(?:19|20)\d{2}\s+)?remaster(?:ed)?(?:\s+(?:19|20)\d{2})?)\)\z/i

    def self.key(value)
      value.to_s.unicode_normalize.delete("\u200B\uFEFF").tr("‘’ʼ", "'''").tr("‐‑", "-").downcase.squish
    end

    def self.match?(first, second)
      first.present? && second.present? && key(first) == key(second)
    end

    FEATURE_SUFFIX = /\s+(?:\((?:feat\.?|ft\.?|featuring)\s+([^()\[\]]+)\)|\[(?:feat\.?|ft\.?|featuring)\s+([^()\[\]]+)\]|(?:[-–—]\s+)?(?:feat\.?|ft\.?|featuring)\s+([^()\[\]]+))\s*\z/i

    def self.featured_credit(title)
      suffix = FEATURE_SUFFIX.match(title.to_s) || /\s+[x×]\s+([^()\[\]]+)\z/i.match(title.to_s)
      return unless suffix && suffix.pre_match.strip.present?

      guest = suffix.captures.compact.first.strip
      [ suffix.pre_match.strip, guest ] if guest.present?
    end

    def self.recording_match?(observed, title, credits)
      recording_comparison(observed, title, credits) == :match
    end

    def self.recording_comparison(observed, title, credits)
      base, guests = featured_credit(observed)
      return match?(observed, title) ? :match : :different_title unless guests
      return :different_title unless credit_key(base) == credit_key(featured_credit(title)&.first || title)

      entries = Array(credits).drop(1).first(16).group_by do |credit|
        credit.dig("artist", "id").presence || credit_key(credit["name"])
      end
      names = entries.values.map do |group|
        group.flat_map do |credit|
          [ credit["name"], credit.dig("artist", "name"), *Array(credit.dig("artist", "aliases")).pluck("name") ]
        end.compact.map { |name| key(name) }.reject(&:empty?).uniq
      end.reject(&:empty?)
      separators = %w[and with feat featuring]
      separators.concat(Array(credits).drop(1).map { |credit| key(credit["joinphrase"]) }.reject(&:empty?))
      separator = /\A(?:\s*[,;&+×\/]\s*(?:and\s+)?|\s+(?:#{Regexp.union(separators)})\s+)/
      rest = key(guests)
      return :match if guest_sequence?(rest, names, separator)
      return :missing_credit if names.empty? || names.flatten.any? { |name| rest.start_with?(name) }

      :conflicting_credit
    end

    def self.guest_sequence?(text, names, separator)
      names.each_with_index.any? do |aliases, index|
        aliases.sort_by { |name| -name.length }.any? do |name|
          next false unless text.start_with?(name)
          next true if text == name

          remaining = text.delete_prefix(name)
          next false unless separator.match?(remaining)

          guest_sequence?(remaining.sub(separator, ""), names.each_with_index.filter_map { |entry, i| entry unless i == index }, separator)
        end
      end
    end
    private_class_method :guest_sequence?

    def self.contextual_base(title)
      suffix = /\s+(?:\(from\s+[^()\[\]]+\)|\[from\s+[^()\[\]]+\])\z/i.match(title.to_s)
      suffix&.pre_match&.strip&.presence
    end

    def self.alternate_titles(title)
      base = featured_credit(title)&.first || title.to_s
      qualifier = base.sub(/\s+[(\[][^()\[\]]+[)\]]\z/, "")
      subtitle = base.split(/:\s+|\s+[–—]\s+/, 2)
      [ credit_key(base), qualifier, *subtitle.reverse ].map(&:strip)
        .reject { |value| value.length < 3 || key(value) == key(title) }.uniq
    end

    def self.credit_key(name)
      key(name).gsub(/[^[:alnum:]]+/, " ").strip
    end

    def self.album_base(value)
      value.to_s.sub(EDITION_SUFFIX, "")
    end

    def self.album_slot_match?(observed, title, interpretation, credits:)
      return true if TitleInterpretation.slot_match?(observed, title, interpretation, credits:)
      return false if interpretation || featured_credit(observed)

      # A spelled-out symbol is corroboration only within a credited album slot.
      stylized = [ observed, title ].map { |value| key(value).gsub(/[♥❤]\uFE0F?/, "love") }
      return true if stylized.first == stylized.last && [ observed, title ].any? { |value| value.to_s.match?(/[♥❤]/) }

      prefix = /\A\(([^()]+)\)\s+(.+)\z/.match(title.to_s)
      prefix && !TitleInterpretation.descriptor(prefix[1]) && match?(observed, prefix[2])
    end

    def self.release_context?(album, release)
      left, right = [ album, release["title"] ].map { |title| album_base(title) }
      match?(album, release["title"]) || match?(left, right) ||
        (left.present? && right.present? && unaccented_album_key(left) == unaccented_album_key(right))
    end

    def self.unaccented_album_key(title)
      key(title).unicode_normalize(:nfd).gsub(/\p{Mn}/, "")
    end
    private_class_method :unaccented_album_key

    def self.displayed_edition?(album, release)
      title, qualifier = release.values_at("title", "disambiguation")
      match?(album, title) || (qualifier.present? && match?(album, "#{title} (#{qualifier})"))
    end
  end
end
