module RecordingResolution
  module SurfaceAttribution
    def self.choices(assessment)
      return [] unless assessment

      mbids = Workspace.candidates(assessment).pluck("id")
      ids = CanonicalCatalog::ExternalIdentity.musicbrainz_targets("recording", mbids).values
      Recording.where(id: ids)
        .includes(canonical_membership: :survivor).map(&:effective_recording).uniq.select(&:verified_release_membership?)
    end
  end
end
