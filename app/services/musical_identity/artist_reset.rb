module MusicalIdentity
  module ArtistReset
    TYPE = "ArtistMusicalIdentityReset".freeze
    KIND = "artist_musical_identity_reset".freeze
    SNAPSHOT = "docs/v0.11.1/artist-review-evidence.json".freeze

    def self.active(ids)
      active_revisions(AutomaticAssignment.latest(TYPE, ids))
    end

    def self.active_revisions(revisions)
      revisions.reject { |_, revision| revision.evidence["reverts_reset_id"] }
    end

    def self.activated?
      CatalogRevision.exists?(entity_type: TYPE)
    end

    def self.evaluations(artists)
      policy = AutomaticAssignment
      sources = policy.latest(policy::EVIDENCE_TYPE, artists.map(&:id))
      snapshot_path = Rails.root.join(SNAPSHOT)
      snapshot = JSON.parse(snapshot_path.read).index_by { |row| row["mbid"] }
      snapshot_ref = { "path" => SNAPSHOT, "sha256" => Digest::SHA256.file(snapshot_path).hexdigest }

      policy.identity_ids(artists).to_h do |artist, ids|
        mbid = ids.first if ids.one?
        retained = policy.retained(artist, mbid) if mbid
        result = if ids.empty?
          neutral("no_musicbrainz_artist")
        elsif !mbid
          neutral("conflicting_musicbrainz_artist_ids")
        elsif retained
          evaluate(retained.evidence.fetch("musicbrainz"), "source_revision_id" => retained.id)
        elsif snapshot.key?(mbid)
          evaluate(snapshot.fetch(mbid).fetch("metadata").merge("id" => mbid), "retained_snapshot" => snapshot_ref)
        elsif sources[artist.id]&.evidence&.fetch("missing_mbid", nil) == mbid
          neutral("musicbrainz_artist_not_found").merge("mbid" => mbid, "source_revision_id" => sources.fetch(artist.id).id)
        else
          { "outcome" => "metadata_pending", "mbid" => mbid }
        end
        [ artist, result ]
      end
    end

    def self.evaluate(source, provenance)
      result = GenreInterpretation.call(source)
      if result["colors"].empty?
        rows = Array(source["genres"]) + Array(source["tags"])
        result["neutral_reason"] = if rows.empty?
          "no_genre_or_tag_metadata"
        elsif rows.grep(Hash).none? { |row| row["count"].is_a?(Integer) && row["count"].positive? }
          "no_positive_votes"
        else
          "no_reviewed_guide_affinity"
        end
      end
      result.merge("musicbrainz" => source).merge(provenance)
    end
    private_class_method :evaluate

    def self.neutral(reason)
      GenreInterpretation.call({}).merge("neutral_reason" => reason, "selection_reason" => reason.humanize)
    end
    private_class_method :neutral

    def self.apply!(through_id)
      Artist.transaction do
        artists = Artist.where(id: ..through_id).order(:id).lock.to_a
        raise ArgumentError, "No Artists in the specified range" if artists.empty?
        raise ArgumentError, "The one-time Artist reset is already recorded" if CatalogRevision.exists?(entity_type: TYPE)

        results = evaluations(artists)
        pending = results.count { |_, result| result["outcome"] == "metadata_pending" }
        raise ArgumentError, "Metadata is pending for #{pending} Artists. Nothing was applied." if pending.positive?

        decisions = MusicalIdentityDecision.latest_for(artists)
        legacy_rejections = AutomaticAssignment.legacy_rejections(artists.map(&:id)).to_set
        prior_automatic = AutomaticAssignment.latest(AutomaticAssignment::TYPE, artists.map(&:id))
        summaries = inheritance_snapshot
        results.each do |artist, result|
          import = CatalogImport.create!(kind: KIND, entity_id: artist.id, state: "imported", due_at: Time.current,
            context: { "through_id" => through_id })
          CatalogRevision.create!(entity_type: TYPE, entity_id: artist.id, catalog_import: import,
            evidence: result.merge("superseded_shared_decision_id" => decisions[[ "Artist", artist.id ]]&.id,
              "superseded_legacy_neutral" => legacy_rejections.include?(artist.id),
              "prior_automatic_revision_id" => prior_automatic[artist.id]&.id))
        end
        after = inheritance_snapshot
        affected = after.to_h do |entity_type, palettes|
          previous = summaries.fetch(entity_type)
          changed = (previous.keys | palettes.keys).count { |key| previous[key] != palettes[key] }
          [ entity_type, changed ]
        end
        report = summarize(results).merge("shared_decisions_replaced" => decisions.size,
          "deliberate_neutral_replaced" => decisions.values.count { |decision| decision.colors.empty? },
          "legacy_neutral_decisions_replaced" => legacy_rejections.size,
          "inherited_palettes_changed" => affected, "inheriting_after_reset" => after.transform_values(&:size))
        first_artist = artists.first
        marker = CatalogImport.latest(KIND, first_artist.id)
        marker.update!(context: marker.context.merge("report" => report))
        report
      end
    end

    def self.revert!
      Artist.transaction do
        ids = CatalogRevision.where(entity_type: TYPE).distinct.pluck(:entity_id)
        artists = Artist.where(id: ids).order(:id).lock.to_a
        resets = active(artists.map(&:id))
        resets.each do |artist_id, revision|
          CatalogRevision.create!(entity_type: TYPE, entity_id: artist_id, catalog_import: revision.catalog_import,
            evidence: { "reverts_reset_id" => revision.id })
        end
        resets.size
      end
    end

    def self.summarize(results)
      rows = results.values
      assigned = rows.select { |row| row["outcome"] == "assigned" }
      { "evaluated" => rows.size, "one_color" => assigned.count { |row| row["colors"].one? },
        "two_colors" => assigned.count { |row| row["colors"].size == 2 },
        "neutral_by_reason" => rows.filter_map { |row| row["neutral_reason"] }.tally,
        "artists_with_ties" => rows.count { |row| row["ties"].present? },
        "ties_resolved" => rows.sum { |row| Array(row["ties"]).size },
        "metadata_pending" => rows.count { |row| row["outcome"] == "metadata_pending" } }
    end

    def self.inheritance_snapshot
      [ Release, Recording ].to_h do |model|
        inherited = {}
        model.find_in_batches do |entries|
          _, palettes = MusicalIdentityDecision.presentation_for(entries)
          palettes.each { |key, palette| inherited[key.last] = palette.fetch(:colors) }
        end
        [ model.name, inherited ]
      end
    end
    private_class_method :inheritance_snapshot
  end
end
