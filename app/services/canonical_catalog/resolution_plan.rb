module CanonicalCatalog
  class ResolutionPlan
    attr_reader :recording, :proposals, :observation_count, :identity

    def initialize(assessment, mbid, observation_count, identity: nil, contexts: nil)
      @assessment = assessment
      @mbid = mbid
      @identity = identity || RecordingIdentity.new(assessment, mbid)
      @recording = @identity.recording
      @observation_count = observation_count
      @proposals = []
      return if RecordingResolution::ReleaseReview.new(assessment.evidence).policy

      @proposals = ReviewedConstruction.resolution_choices(assessment, mbid, recording, source_ids: @identity.source_ids || [ mbid ], contexts:).sort_by do |choices|
        data = choices.first.construction.base.data
        [ data.dig("release-group", "primary-type") == "Album" ? 0 : 1, data.fetch("date"), data.fetch("id") ]
      end.flatten
      if @identity.reviewed_equivalence.is_a?(ReviewedRecordingEquivalence::CatalogChoice)
        @proposals = ReviewedConstruction.for(assessment, mbid, source_ids: [ mbid ]).select do |proposal|
          edition_id(proposal) == @identity.reviewed_equivalence.source_edition.data.fetch("id") && proposal.existing.nil?
        end
      elsif @identity.reviewed_equivalence
        @proposals = @proposals.select { |proposal| edition_id(proposal) == @identity.reviewed_equivalence.reference.data.fetch("id") }
      else
        group = @proposals.first&.construction&.base&.data&.dig("release-group", "id")
        publications = Array(assessment.evidence.dig("recording_publications", mbid, "verified_publications"))
        groups = publications.filter_map { |row| row.dig("release-group", "id") }.to_set.add(group)
        @proposals = @proposals.select { |proposal| groups.include?(proposal.construction.base.data.dig("release-group", "id")) }
      end
    end

    def edition_id(proposal)
      proposal.construction.base.data.fetch("id")
    end

    def artists(proposal)
      construction = proposal.construction
      tracks = construction.base.slots + construction.additional_slots
      credits = [ *Array(construction.base.data["artist-credit"]), *tracks.flat_map { |slot| Array(slot.dig(:recording, "artist-credit")) } ]
      artists = credits.filter_map { |credit| credit["artist"] }.uniq { |artist| artist["id"] }
      ids = ExternalIdentity.musicbrainz_targets("artist", artists.pluck("id"))
      existing = Artist.where(id: ids.values).index_by(&:id)
      artists.map { |artist| [ artist, existing[ids[artist["id"]]] ] }
    end

    def track_recordings(proposal)
      construction = proposal.construction
      tracks = construction.base.slots + construction.additional_slots
      mbids = tracks.map { |track| track.dig(:recording, "id") }.uniq
      heads = RecordingSourceDecision.heads(mbids)
      direct = ExternalIdentity.musicbrainz_targets("recording", mbids)
      aliases = Array(identity.aliases).pluck("id")
      existing = mbids.filter_map do |id|
        if heads[id] || direct[id]
          [ id, heads[id]&.recording_id || direct[id], heads[id]&.id ]
        elsif recording && aliases.include?(id)
          [ id, recording.id, nil ]
        end
      end
      planned = (mbids - existing.map(&:first)).map { |id| aliases.include?(id) ? identity.target["id"] : id }.uniq
      [ planned.size, existing ]
    end

    def fingerprint
      proposals_state = proposals.map do |proposal|
        _, recordings = track_recordings(proposal)
        [ edition_id(proposal), ReviewedConstruction.head(proposal.existing),
          artists(proposal).map { |artist, existing| [ artist["id"], existing&.id ] }, recordings ]
      end
      memberships = recording.admitted_releases.where.not(catalog_verified_at: nil).reorder(:id).pluck(:id) if recording
      state = [ @assessment.id, @mbid, identity.signature, recording&.id, observation_count, memberships, proposals_state ]
      if recording&.canonical_membership
        ids = EffectiveRecordingMembership.members_of(recording)
        state << EffectiveRecordingMembership.where(recording_id: ids).order(:recording_id)
          .pluck(:recording_id, :survivor_id, :recording_reconciliation_id)
        state << CatalogTrackSlot.joins(:release).where(recording_id: ids).where.not(releases: { catalog_verified_at: nil })
          .order(:id).pluck(:id, :release_id, :source_recording_mbid)
      end
      Digest::SHA256.hexdigest(state.to_json)
    end
  end
end
