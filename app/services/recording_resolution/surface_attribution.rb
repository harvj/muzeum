module RecordingResolution
  module SurfaceAttribution
    def self.choices(assessment)
      return [] unless assessment

      mbids = Workspace.candidates(assessment).pluck("id")
      Recording.where(mbid: mbids).or(Recording.where(id: RecordingSourceDecision.heads(mbids).values.map(&:recording_id)))
        .includes(canonical_membership: :survivor).map(&:effective_recording).uniq.select(&:verified_release_membership?)
    end
  end
end
