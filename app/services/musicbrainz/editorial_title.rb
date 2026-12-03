module Musicbrainz
  module EditorialTitle
    def self.match?(observed, returned, publication:)
      titles = RecordingResolution::DiscoveryTitle
      return true if titles.match?(observed, returned)

      caption, separator, suffix = observed.to_s.rpartition(/\s+[-–—]\s+/)
      separator.present? && titles.match?(suffix, publication) && titles.match?(caption, returned)
    end
  end
end
