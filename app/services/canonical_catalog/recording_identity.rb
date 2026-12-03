module CanonicalCatalog
  class RecordingIdentity
    attr_reader :recording, :target, :aliases, :signature, :source_ids, :reviewed_equivalence

    def initialize(assessment, mbid)
      evidence = assessment.evidence
      rows = RecordingResolution::Workspace.candidate_evidence(evidence)
      sources = rows.index_by { |row| row["id"] }
      (evidence["recording_publications"] || {}).each do |id, history|
        source = history["verified_recording"]
        sources[id] = (sources[id] || {}).merge(source) if source
      end
      editions = Array(evidence["construction_editions"]).filter_map do |data|
        next unless Edition.collection_context?(data)

        Edition.new(data, data.fetch("id"))
      rescue Store::Unverified
        nil
      end
      TrackComparison.corroborate_companion_editions(editions).each do |edition|
        edition.slots.each do |slot|
          source = slot.fetch(:recording)
          next if source["companion_edition_edits"].blank?

          id = source.fetch("id")
          current = sources[id] || source
          sources[id] = current.merge("companion_edition_edits" =>
            Array(current["companion_edition_edits"]) | source.fetch("companion_edition_edits"))
        end
      end
      chosen = sources[mbid]
      return unless chosen

      peers = sources.values.select do |source|
        Clients::Musicbrainz::MBID.match?(source["id"].to_s) &&
          TrackComparison.compare({ recording: chosen }, { recording: source }) == :equivalent
      end
      peers = [ chosen ] unless peers.combination(2).all? { |left, right| TrackComparison.compare({ recording: left }, { recording: right }) == :equivalent }
      heads = RecordingSourceDecision.heads(peers.pluck("id"))
      targets = ExternalIdentity.musicbrainz_targets("recording", peers.pluck("id"))
      records = Recording.where(id: targets.values).index_by(&:id)
      current = peers.to_h { |source| [ source["id"], records[targets[source["id"]]] ] }
      existing = current.values.compact.uniq
      @recording = current[mbid] || existing.first if current[mbid] || existing.one?
      @target = sources[@recording&.mbid] || peers.find { |source| TrackComparison.title_key(source["disambiguation"]) == "explicit" } || chosen
      @target = chosen if existing.many?
      @aliases = existing.many? ? [] : peers.reject { |source| current[source["id"]] || source["id"] == (@recording&.mbid || @target["id"]) }
      @source_ids = existing.many? ? [ mbid ] : peers.pluck("id")
      @signature = [ @target["id"], current.map { |id, record| [ id, record&.id, heads[id]&.id ] }.sort ]
    end

    def self.review(assessment, mbid, reference)
      choices = if reference.to_s.start_with?("catalog-")
        ReviewedRecordingEquivalence.catalog_choices(assessment, mbid)
      else
        ReviewedRecordingEquivalence.choices(assessment, mbid)
      end
      choice = choices.find { |item| item.key == reference }
      raise Store::Unverified, "The selected recording equivalence is no longer supported." unless choice

      identity = new(assessment, mbid)
      identity.use_reviewed_equivalence(choice)
      identity
    end

    def use_reviewed_equivalence(choice)
      @reviewed_equivalence = choice
      if choice.is_a?(ReviewedRecordingEquivalence::CatalogChoice)
        @recording = choice.recording
        @target = choice.target.merge("id" => recording.mbid)
        @aliases = [ choice.source ]
        @source_ids = [ choice.source.fetch("id"), recording.mbid ]
        @signature = [ "publication_review", signature, choice.key, choice.source_edition.data.fetch("id"),
          choice.source_slot[:track_mbid], choice.catalog_slot.track_mbid, choice.catalog_slot.evidence_recording_mbid,
          recording.id, choice.target, choice.same_song ]
        return
      end
      @target = choice.target
      @recording = Recording.find_by(mbid: target.fetch("id"))
      @aliases = [ choice.source ]
      @source_ids = [ choice.source.fetch("id"), target.fetch("id") ]
      @signature = [ "listener_review", signature, choice.reference.data.fetch("id"), choice.source_edition.data.fetch("id"),
        target.fetch("id"), recording&.id, choice.position ]
    end

    def fingerprint
      Digest::SHA256.hexdigest(signature.to_json)
    end

    def apply!(assessment, user)
      record = recording || Store.recording!(target)
      aliases.each do |source|
        provenance = if reviewed_equivalence.is_a?(ReviewedRecordingEquivalence::CatalogChoice)
          choice = reviewed_equivalence
          { appearance_edition_mbid: choice.source_edition.data.fetch("id"), appearance_track_mbid: choice.source_slot[:track_mbid],
            canonical_release_id: choice.catalog_slot.release_id, canonical_track_mbid: choice.catalog_slot.track_mbid,
            canonical_slot_recording_mbid: choice.catalog_slot.evidence_recording_mbid }
        elsif reviewed_equivalence
          { reference_edition_mbid: reviewed_equivalence.reference.data.fetch("id"),
            appearance_edition_mbid: reviewed_equivalence.source_edition.data.fetch("id"), sequence_position: reviewed_equivalence.position }
        else
          {}
        end
        RecordingSourceDecision.revise!(source:, recording: record, expected_head: nil,
          actor: "listener:#{user.id}", reason: (reviewed_equivalence ? "Explicit listener-reviewed equivalence" : "Corroborated recording identity"),
          assessment_id: assessment.id, compared_with: target, **provenance)
      end
      record
    end
  end
end
