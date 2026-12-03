module PublicationEvidence
  class ReviewedRelease
    SOURCES = JSON.parse(Rails.root.join("config/reviewed_contribution_sources.json").read).freeze

    def self.find(source)
      url = URI.parse(source.to_s.strip)
      return unless url.is_a?(URI::HTTPS) && url.userinfo.nil? && url.port == 443

      canonical_url = URI::HTTPS.build(host: url.host, path: url.path).to_s
      SOURCES[canonical_url]&.merge("source" => canonical_url)
    rescue URI::InvalidURIError, URI::InvalidComponentError
      nil
    end
  end
end
