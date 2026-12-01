module RecordingResolution
  class SongRecognition
    def initialize(assessment, mbid)
      @assessment = assessment
      candidate = Workspace.candidates(assessment).find { |item| item["id"] == mbid } || {}
      @source = candidate.merge(SongReview.source(assessment, mbid))
      @mbid = mbid
    end

    def candidates
      return [] if artist_mbids.empty? || @source["title"].blank?

      artist_recordings = RecordingArtist.joins(:artist).where(artists: { mbid: artist_mbids }).select(:recording_id)
      links = SongRecordingDecision.heads.where(recording_id: artist_recordings).where.not(song_id: nil).includes(:song, recording: [ :artists, :admitted_releases ])
      links.filter_map do |link|
        next unless link.recording.admitted_releases.any?(&:catalog_verified_at)

        other = link.evidence.fetch("recording", {})
        other_works = work_ids(other)
        next if works.any? && other_works.any? && (works & other_works).empty?
        same_credits = link.recording.artists.map(&:mbid).uniq.sort == artist_mbids.sort
        same_title = [ link.recording.title, link.song.title ].any? { |title| base_title(title) == base_title(@source.fetch("title")) }
        next unless (works & other_works).any? || (same_credits && same_title)

        link.song
      end.uniq.sort_by(&:id)
    end

    def self.association_head(recording)
      return unless recording

      SongRecordingDecision.heads.find_by(recording:) ||
        SongRecordingDecision.heads.where(recording_id: EffectiveRecordingMembership.members_of(recording)).where.not(song_id: nil).first
    end

    # Ordinary confirmation supplies the first verified recording for a new Song.
    # Existing Song identities require an explicit relationship decision.
    def apply!(listener:, recording:, choice:)
      if (head = self.class.association_head(recording))
        if choice.present? && !(recording.canonical_membership && head.song_id.to_s == choice)
          raise ActiveRecord::StaleObjectError.new(head, "confirm Song association")
        end

        return
      end
      possible = candidates
      if choice.present?
        song = possible.find { |candidate| candidate.id.to_s == choice } || raise(ArgumentError)
      elsif possible.empty? && artist_mbids.any? && @source["title"].present? && recording.artists.any?
        song = Song.create!(title: base_title(@source.fetch("title"), normalize: false),
          artist_credit: recording.artists.map(&:name).join(", "))
      end
      return unless song

      SongRecordingDecision.record!(listener:, recording:, song:, assessment: @assessment, expected_head: nil,
        reason: choice.present? ? "Confirmed Song association during recording resolution" : "Song established from first verified recording",
        evidence: { "source_recording_mbid" => @mbid, "recording" => @source.slice("disambiguation", "relationships"),
          "credited_artist_mbids" => artist_mbids, "work_mbids" => works })
    end

    private

    def artist_mbids
      @artist_mbids ||= Array(@source["artist-credit"]).filter_map { |credit| credit.dig("artist", "id") }.uniq
    end

    def works
      @works ||= work_ids(@source)
    end

    def work_ids(source)
      Array(source["relationships"]).filter_map do |relation|
        relation.dig("target", "id") if relation["target_type"] == "work" && relation["type"] == "performance"
      end.uniq
    end

    def base_title(title, normalize: true)
      base = TitleInterpretation.call(title)&.fetch("base_title") || title
      normalize ? base.squish.downcase : base
    end
  end
end
