module RecordingResolution
  class SongReview
    attr_reader :recordings, :links, :songs, :shared_work, :candidate_ids

    def initialize(assessment, ranking)
      candidates = Workspace.candidates(assessment).index_by { |item| item["id"] }
      supported = ranking.filter_map do |rank|
        next unless rank.dig("inputs", "artist_name", "state") == "positive"

        candidates[rank["recording_mbid"]]
      end
      @candidate_ids = supported.pluck("id")
      @recordings = Recording.where(mbid: supported.pluck("id")).joins(:admitted_releases)
        .where(releases: { catalog_verified_at: ..Time.current }).distinct.order(:id).to_a
      @links = SongRecordingDecision.heads.where(recording: recordings).index_by(&:recording_id)
      @songs = Song.where(id: links.values.filter_map(&:song_id)).index_by(&:id)
      @shared_work = supported.filter_map do |candidate|
        data = self.class.source(assessment, candidate["id"])
        Array(data["relationships"]).filter_map do |relation|
          relation.dig("target", "id") if relation["target_type"] == "work" && relation["type"] == "performance"
        end.uniq
      end.flatten.tally.select { |_, count| count > 1 }.keys
    end

    def self.source(assessment, mbid)
      evidence = assessment.evidence
      evidence.dig("additional_recording_publications", mbid, "exact_recording") ||
        evidence.dig("recording_publications", mbid, "verified_recording") ||
        Workspace.candidates(assessment).find { |candidate| candidate["id"] == mbid } || {}
    end

    def available?
      candidate_ids.many? || songs.any?
    end
  end
end
