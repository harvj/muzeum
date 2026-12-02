module CanonicalCatalog
  class Edition
    MAX_TRACKS = 200
    STANDARD_PROGRAMS = JSON.parse(Rails.root.join("config/reviewed_standard_programs.json").read).freeze

    def standard_program_review
      STANDARD_PROGRAMS[data.dig("release-group", "id")]
    end

    def reviewed_standard_program?
      review = standard_program_review
      review && self.class.collection_context?(data) && !self.class.mispressing?(data) &&
        data["id"] == review["reference"] && slots.pluck(:title) == review["ordered_titles"] &&
        (!review.key?("ordered_recording_mbids") || slots.pluck(:source_recording_mbid) == review["ordered_recording_mbids"])
    end

    PUBLICATION_SOURCES = JSON.parse(Rails.root.join("config/reviewed_publication_sources.json").read).freeze

    def self.publication_corroboration(data)
      source = PUBLICATION_SOURCES[data["id"]]
      return unless source && source.values_at("title", "date", "artist_mbids", "ordered_titles") == [
        data["title"], data["date"], Array(data["artist-credit"]).map { |credit| credit.dig("artist", "id") },
        Array(data["media"]).flat_map { |medium| Array(medium["tracks"]).pluck("title") }
      ]

      source
    end

    attr_reader :data, :slots

    def initialize(data, mbid, recording_mbid: nil)
      @data = data
      raise Store::Unverified, "Release edition identity could not be verified" unless data && data["id"] == mbid

      @slots = Array(data["media"]).flat_map do |medium|
        tracks = medium["tracks"]
        unless !medium["extra-track-layout"] && medium["position"].is_a?(Integer) && medium["position"].positive? &&
            tracks.is_a?(Array) && medium["track-count"] == tracks.length
          raise Store::Unverified, "Provider track listing is incomplete"
        end

        tracks.map { |track| slot(medium["position"], track) }
      end.sort_by { |track| track.values_at(:medium, :position) }
      if slots.empty? || slots.size > MAX_TRACKS || slots.map { |track| track.values_at(:medium, :position) }.uniq.size != slots.size
        raise Store::Unverified, "Track listing is empty, exceeds the import limit, or has conflicting positions"
      end
      if recording_mbid && slots.none? { |track| track.dig(:recording, "id") == recording_mbid }
        raise Store::Unverified, "Selected recording is absent from this release edition"
      end
    end

    def self.mispressing?(data)
      data["disambiguation"].to_s.match?(/\bmispress(?:ed|ing)?\b/i)
    end

    def self.original_context?(data)
      collection_context?(data) && launch_date_compatible?(data["date"], data.dig("release-group", "first-release-date"))
    end

    def self.launch_date_compatible?(edition_date, launch_date)
      return false if edition_date.blank? || launch_date.blank?

      edition = EffectiveReleaseDate.new(edition_date)
      launch = EffectiveReleaseDate.new(launch_date)
      edition_date.length <= launch_date.length && edition.first_day && launch.first_day &&
        edition.first_day <= launch.last_day && launch.first_day <= edition.last_day
    end

    def self.collection_context?(data)
      collection_reference?(data) && publication_state(data) == :eligible
    end

    def self.collection_reference?(data)
      group = data["release-group"] || {}
      comparable_title = group["title"].blank? || RecordingResolution::DiscoveryTitle.match?(
        RecordingResolution::DiscoveryTitle.album_base(data["title"]), group["title"])
      comparable_title && Clients::Musicbrainz::MBID.match?(group["id"].to_s) &&
        data["date"].present? && group["first-release-date"].present?
    end

    def self.publication_state(data)
      status = data["status"].presence
      return :eligible if %w[Official Withdrawn].include?(status)
      return :eligible if publication_corroboration(data)
      return :conflicting_status if status

      return :eligible if data["title"].present? && data["date"].present? && Array(data["artist-credit"]).any? do |credit|
        Clients::Musicbrainz::MBID.match?(credit.dig("artist", "id").to_s)
      end

      :missing_status
    end

    private

    def slot(medium, track)
      recording = track["recording"]
      unless recording.is_a?(Hash) && track["position"].is_a?(Integer) && track["position"].positive?
        raise Store::Unverified, "A track slot lacks a recording or position"
      end

      Store.mbid!(recording["id"])
      Store.name!(recording["title"])
      recording = recording.merge("artist-credit" => track["artist-credit"]) if recording["artist-credit"].blank?
      { medium:, position: track["position"], number: track["number"], track_mbid: Store.mbid!(track["id"]),
        title: Store.name!(track["title"]), source_recording_mbid: recording.fetch("id"),
        duration_ms: track["length"].is_a?(Integer) && track["length"].positive? ? track["length"] : nil,
        source_artist_credit: track["artist-credit"].presence || recording["artist-credit"], recording: }
    end
  end
end
