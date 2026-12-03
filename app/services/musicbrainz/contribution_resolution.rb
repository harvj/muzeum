module Musicbrainz
  class ContributionResolution
    Unverified = CanonicalCatalog::Store::Unverified

    def initialize(request, assessment, draft, edition, store:)
      @request, @assessment, @draft, @edition, @store = request, assessment, draft, edition, store
    end

    def apply!
      user = User.lock.find(@draft.user_id)
      play = @draft.scrobble
      user.managed_archive_grants.lock.find_by!(lastfm_account_id: play.lastfm_account_id)
      surface = RecordingResolution::Ledger.attach!(play)
      surface.lock!
      workspace = RecordingResolution::Workspace.new(user)
      if workspace.history(surface).exists?(scrobble_id: nil)
        raise Unverified, "The surface already has a decision. Review the contribution in Resolution."
      end
      seed = ReleaseSeed.new(@draft.fields)
      artist_id = seed.fields["artist_mbid"]
      if artist_id.blank? || CanonicalCatalog::Edition.publication_state(@edition.data) != :eligible
        raise Unverified, "Verify the artist and publication in Resolution."
      end

      matches = @edition.slots.select do |slot|
        EditorialTitle.match?(surface.track, slot[:title], publication: @edition.data["title"]) &&
          RecordingResolution::DiscoveryTitle.match?(surface.artist, slot[:source_artist_credit]&.first&.fetch("name", nil)) &&
          slot[:source_artist_credit]&.first&.dig("artist", "id") == artist_id
      end
      raise Unverified, "Choose the recording in Resolution." unless matches.one?

      source = matches.first.fetch(:source_recording_mbid)
      candidates = RecordingResolution::Workspace.candidates(@assessment)
      competing = candidates.any? do |candidate|
        candidate["id"] != source &&
          Array(candidate["artist-credit"]).any? { |credit| credit.dig("artist", "id") == artist_id } &&
          (RecordingResolution::DiscoveryTitle.recording_match?(surface.track, candidate["title"], candidate["artist-credit"]) ||
            EditorialTitle.match?(surface.track, candidate["title"], publication: @edition.data["title"]))
      end
      raise Unverified, "Review the competing recording identities in Resolution." if competing

      plan = CanonicalCatalog::ResolutionPlan.new(@assessment, source, 0)
      eligible = plan.proposals.any? { |proposal| plan.edition_id(proposal) == @edition.data["id"] }
      raise Unverified, "Review the returned edition in Resolution." unless eligible

      @store.release(@edition.data, @edition.slots, strict_collection: true)
      record = RecordingSourceDecision.resolve(source)
      raise Unverified, "Verify the recording membership in Resolution." unless record&.verified_release_membership?

      song = RecordingResolution::SongRecognition.new(@assessment, source)
      if RecordingResolution::SongRecognition.association_head(record).nil? && song.candidates.any?
        raise Unverified, "Review the possible existing Song in Resolution."
      end
      song.apply!(listener: user, recording: record, choice: nil)
      RecordingResolution::Ledger.record!(listener: user, scrobble: play, scope: :surface,
        mode: "resolved", reason: "Listener-authorized MusicBrainz contribution", recording: record, assessment: @assessment,
        metadata: { "contribution_draft_id" => @draft.id, "source_recording_mbid" => source,
          "verified_release_mbid" => @edition.data.fetch("id") })
      @request.update!(context: @request.context.merge("contribution_resolved" => true))
    end
  end
end
