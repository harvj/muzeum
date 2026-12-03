module RecordingResolution
  class PublicationContext
    def initialize(surface, evidence)
      @interpretation = evidence["title_interpretation"]
      @album = surface.album
      @canonical = evidence["canonical_publication"] || {}
      checked = ReleaseProvenance.editions(evidence).reject { |edition| CanonicalCatalog::Edition.mispressing?(edition.data) }
      @memberships = checked.flat_map do |edition|
        edition.slots.map { |slot| [ slot[:source_recording_mbid], edition.data ] }
      end.group_by(&:first)
      @editions = checked.select do |edition|
        CanonicalCatalog::Edition.publication_state(edition.data) == :eligible && DiscoveryTitle.release_context?(@album, edition.data)
      end
    end

    def live_version(recording_mbid)
      releases = @memberships.fetch(recording_mbid, []).map(&:last)
      live, other = releases.partition { |edition| Array(edition.dig("release-group", "secondary-types")).include?("Live") }
      return if live.empty? || other.any? { |edition| Array(edition.dig("release-group", "secondary-types")).exclude?("Compilation") }

      live.any? { |edition| DiscoveryTitle.release_context?(@album, edition) } ? :reported : :unreported
    end

    def matches(recording_mbid, observed_title)
      @editions.flat_map do |edition|
        data = edition.data
        group = data.dig("release-group", "id")
        next [] if @canonical["release_group_mbid"].present? && group != @canonical["release_group_mbid"]

        disputed = ReleaseReview::REVIEWS.dig(group, "disputed", data["id"]).present?
        edition.slots.each.with_index(1).filter_map do |slot, position|
          next unless slot[:source_recording_mbid] == recording_mbid
          next unless [ slot[:title], slot.dig(:recording, "title") ].any? do |title|
            DiscoveryTitle.album_slot_match?(observed_title, title, @interpretation, credits: slot[:source_artist_credit])
          end

          { "id" => data["id"], "title" => data["title"], "date" => data["date"], "country" => data["country"],
            "position" => position, "duration_ms" => slot[:duration_ms], "disputed" => disputed,
            "launch_program" => CanonicalCatalog::Edition.original_context?(data) }
        end
      end
    end

    def support(appearances, local_context)
      independent = appearances.reject { |appearance| appearance["disputed"] }
      designated = local_context.present? && local_context["edition_mbid"] == @canonical["edition_mbid"]
      mastering_year = TitleInterpretation.mastering_year(@interpretation) ||
        TitleInterpretation.mastering_year(TitleInterpretation.call(@album))
      matching_year = mastering_year && independent.any? { |appearance| appearance["date"].to_s.first(4) == mastering_year.to_s }
      return [ 4, "Verified on the reported mastering year’s edition and the designated album" ] if matching_year && designated
      return [ 3, "Verified on an edition from the reported mastering year" ] if matching_year
      if designated && independent.any? { |appearance| appearance["id"] != @canonical["edition_mbid"] }
        return [ 3, "Verified on the designated album and another checked edition" ]
      end
      if DiscoveryTitle.album_base(@album) != @album && independent.any? { |appearance| appearance["launch_program"] }
        return [ 3, "Verified track on the album’s launch program" ]
      end
      return [ 2, "Verified track on the reported album" ] if independent.any?
      return [ 1, "Verified track on a disputed regional program" ] if appearances.any?

      [ 0, nil ]
    end
  end
end
