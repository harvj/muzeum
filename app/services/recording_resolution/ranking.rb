module RecordingResolution
  class Ranking
    VERSION = "recording-ranking-v1"
    SOURCE_HINTS_VERSION = "recording-ranking-v2-source-hints"
    CONTEXT_VERSION = "recording-ranking-v5-publication-context"
    SOURCE_HINTS_VERSIONS = [ SOURCE_HINTS_VERSION, "recording-ranking-v4-publication-context", CONTEXT_VERSION ].freeze
    VERSION_MARKERS = /\b(live|remix|acoustic|demo|alternate|edit|instrumental|remaster)(?:ed)?\b/i

    def self.call(surface, evidence, discovery: true, caption_bonus: false, source_hints: false)
      candidates = source_hints ? evidence.except("verified_recording") : evidence
      publication_context = PublicationContext.new(surface, evidence) if evidence["contextual_ranking"]
      Workspace.candidate_evidence(candidates).filter_map do |candidate|
        new(surface, evidence, candidate, discovery:, caption_bonus:, source_hints:, publication_context:).evaluate
      end.sort_by { |row| [ -row.fetch("score"), row.fetch("recording_mbid") ] }
    end

    def self.incompatible_versions_only?(ranks)
      ranks.present? && ranks.all? { |rank| rank.dig("inputs", "version", "state") == "contradictory" }
    end

    def self.recommended?(ranks)
      first, second = ranks
      if first&.dig("inputs", "recording_identifier", "state") == "positive" &&
          ranks.drop(1).any? { |rank| rank.dig("inputs", "catalog_release_appearance", "provenance", "relationship") == "matching_catalog_caption" }
        return false
      end
      first && (!second || first["score"] > second["score"]) &&
        first.fetch("inputs").values.none? { |item| item["state"] == "contradictory" } &&
        %w[recording_identifier edition_slot].any? { |key| first.dig("inputs", key, "state") == "positive" }
    end

    def initialize(surface, evidence, candidate, discovery:, caption_bonus:, source_hints:, publication_context:)
      @surface, @evidence, @candidate = surface, evidence, candidate
      @publication_context = publication_context
      @inputs = {}
      @discovery = discovery
      @caption_bonus = caption_bonus
      @source_hints = source_hints
    end

    def evaluate
      source_claims = @evidence.fetch("source_claims", {})
      claims = @source_hints ? {} : source_claims
      id = @candidate.fetch("id")
      credits = Array(@candidate["artist-credit"])
      names = credits.flat_map { |credit| [ credit["name"], credit.dig("artist", "name") ] }.compact
      names << credits.map { |credit| "#{credit['name']}#{credit['joinphrase']}" }.join if credits.any?
      artist_ids = credits.filter_map { |credit| credit.dig("artist", "id") }
      expected_id = (@evidence.dig("verification", "redirected_to") || claims["track_mbid"]).to_s unless @source_hints
      expected_id = expected_id.to_s
      verified = expected_id.present? && id.casecmp?(expected_id) &&
        (@evidence.dig("verified_recording", "id") == id || @candidate["verified_local_claim"] == true)

      factor("recording_identifier", verified ? true : nil, 8, 0, "Verified source recording identifier", nil)
      claimed_other = @evidence.dig("verified_recording", "id") == expected_id && expected_id.present? && !id.casecmp?(expected_id)
      factor("different_verified_recording", claimed_other ? false : nil, 0, -6, nil, "The source recording identifier resolves to a different recording")
      catalog_artist = @evidence["canonical_artist_mbid"] if @source_hints
      primary = credits.first || {}
      primary_match = (catalog_artist.present? && primary.dig("artist", "id") == catalog_artist) ||
        [ primary["name"], primary.dig("artist", "name") ].any? { |name| comparable(@surface.artist, name) }
      featured = DiscoveryTitle.featured_credit(@surface.track)
      if featured && catalog_artist.present? && primary.dig("artist", "id").present?
        primary_match = primary.dig("artist", "id") == catalog_artist
      end
      named_title = primary_match && @candidate.dig("adaptive_search", "strategy") == "established_recording_name" &&
        DiscoveryTitle.match?(@surface.track, @candidate.dig("adaptive_search", "title"))
      title_match = named_title || comparable(@surface.track, @candidate["title"])
      if @candidate["adaptive_search"] && !title_match && primary_match
        observed_title = DiscoveryTitle.credit_key(@surface.track)
        title_match = observed_title.present? && observed_title == DiscoveryTitle.credit_key(@candidate["title"])
      end
      contextual_title = primary_match && @candidate.dig("adaptive_search", "strategy") == "contextual_suffix" &&
        DiscoveryTitle.match?(DiscoveryTitle.contextual_base(@surface.track), @candidate["title"])
      credit_comparison = DiscoveryTitle.recording_comparison(@surface.track, @candidate["title"], credits) if @discovery && primary_match
      credited_title = credit_comparison == :match && !title_match
      title_match = false if credit_comparison.in?([ :missing_credit, :conflicting_credit ])
      interpretation = @discovery && @evidence["title_interpretation"]
      interpreted_title = !!interpretation && primary_match &&
        TitleInterpretation.recording_title_match?(interpretation, @candidate["title"])
      slot_title = @candidate.dig("release_discovery", "track_title") if @discovery
      numbered_caption = !title_match && primary_match && DiscoveryTitle.match?(@surface.track, slot_title) &&
        DiscoveryTitle.match?(slot_title.to_s.split(":", 2).second, @candidate["title"])
      publication_matches = @publication_context.matches(id, @surface.track) if @publication_context && primary_match
      publication_caption = publication_matches.present? && !title_match
      title_explanation = if named_title
        "Matches an established alternate title for this recording"
      elsif publication_caption
        "The checked track on the reported album corroborates the recording title"
      elsif numbered_caption
        "The checked track caption matches; the recording title omits its section prefix"
      elsif interpreted_title && !title_match
        "Recording matches the interpreted title; check the version and release evidence"
      elsif contextual_title
        "Contextual title variant; verify the recording and release separately"
      elsif credited_title
        "Recording title and featured artist credit match"
      else
        "Recording title matches after text normalization"
      end
      if credit_comparison.in?([ :missing_credit, :conflicting_credit ])
        missing = credit_comparison == :missing_credit
        factor("title", missing ? nil : false, 2, -3, title_explanation, "Featured artists differ from the credited recording")
        factor("featured_credit", missing ? nil : false, 0, 0, nil, "Featured artists differ from the credited recording")
      else
        factor("title", credited_title || title_match || publication_caption || numbered_caption || interpreted_title || contextual_title, 2, -3, title_explanation, "Recording title differs")
      end
      catalog_match = catalog_artist.present? && artist_ids.include?(catalog_artist)
      artist_match = catalog_match || names.any? { |name| comparable(@surface.artist, name) } unless names.empty? || @surface.artist.blank?
      factor("artist_name", catalog_match ? true : artist_match, 2, -3,
        catalog_match ? "Verified Muzeum artist identity matches a credited artist" : "Artist name or credited name matches",
        "Artist credit differs")
      artist_id = claims["artist_mbid"]
      factor("artist_identifier", !Clients::Musicbrainz::MBID.match?(artist_id.to_s) || artist_ids.empty? ? nil : artist_ids.any? { |other| artist_id.casecmp?(other) },
        3, -4, "The source artist identifier matches a credited artist", "The source artist identifier differs from the credited artists")
      slot = @evidence.dig("edition", "title").present? && @evidence.dig("edition", "title") == @surface.album &&
        Array(@evidence["slots"]).any? do |entry|
          entry["recording_mbid"] == id && (entry["title"] == @surface.track ||
            credited_title && DiscoveryTitle.recording_match?(@surface.track, entry["title"], credits))
        end
      if featured && credited_title && !slot
        slot = ReleaseProvenance.editions(@evidence).any? do |edition|
          DiscoveryTitle.release_context?(@surface.album, edition.data) && edition.slots.any? do |checked|
            checked[:source_recording_mbid] == id &&
              DiscoveryTitle.recording_match?(@surface.track, checked[:title], checked[:source_artist_credit])
          end
        end
      end
      factor("edition_slot", slot ? true : nil, 4, 0, "A checked MusicBrainz edition contains this track slot", nil)

      observed_versions = versions(credited_title ? DiscoveryTitle.featured_credit(@surface.track).first : @surface.track)
      candidate_versions = versions([ @candidate["title"], @candidate["disambiguation"] ].join(" "))
      candidate_descriptors = Array(TitleInterpretation.call(@candidate["title"])&.fetch("descriptors"))
      candidate_descriptors << TitleInterpretation.descriptor(@candidate["disambiguation"].to_s)
      candidate_descriptors = candidate_descriptors.compact.select { |item| item["kind"] == "version" }
      live_context = @publication_context&.live_version(id)
      candidate_descriptors << { "kind" => "version", "name" => "live", "text" => "live" } if live_context
      candidate_versions |= candidate_descriptors.pluck("name")
      version_match = if observed_versions.any? && candidate_versions.any?
        observed_versions == candidate_versions
      elsif candidate_versions.any? || @candidate["video"] == true
        false
      end
      if interpretation
        observed_versions = musical_versions(interpretation)
        version_match = structured_version_match(interpretation, observed_versions, candidate_descriptors)
        if observed_versions.any? && version_match.nil?
          factor("reported_version_unconfirmed", false, 0, 0, nil, "Catalog evidence does not confirm the reported version")
        end
      end
      if live_context == :reported && candidate_versions == [ "live" ] && @candidate["video"] != true &&
          (interpretation.nil? || TitleInterpretation.mastering_only?(interpretation))
        version_match = true
      end
      factor("version", version_match, 2, -4, "Version markers agree",
        live_context == :unreported ? "Checked publications identify a live performance outside the reported album" :
          "Catalog marks a distinct or video version that the source does not confirm")
      # Last.fm observations do not report track duration. Keep checked slot lengths
      # in publication provenance for review without treating them as playback evidence.
      factor("duration", nil, 0, 0, nil, nil)
      manual = @evidence["manually_verified_mbid"] == id
      factor("manual_lookup", manual ? true : nil, 0, 0, "MusicBrainz verified the manually entered identifier", nil)
      context = @candidate["local_release_context"]
      independent_release_support = context && context["independent_decision_id"]
      if independent_release_support
        factor("local_release_history", true, 2, 0,
          "This stored release contains another recording independently confirmed in your archive", nil)
        @inputs.fetch("local_release_history")["provenance"] = context
      end
      appearance = @candidate["release_discovery"] unless slot
      unless slot || appearance
        reference = Array(@candidate["releases"]).first
        tracklist = @evidence.dig("review_tracklists", reference["id"]) if reference
        if tracklist && Array(tracklist["media"]).any? { |disc| Array(disc["tracks"]).any? { |track| track["recording_mbid"] == id } }
          appearance = reference.merge("relationship" => "verified_catalog_tracklist")
        end
      end
      if @publication_context && title_match_or_mastering?(interpretation) && primary_match
        appearances = publication_matches || []
        if appearances.any?
          weight, explanation = @publication_context.support(appearances, context)
          factor("relevant_publication", true, version_match == false ? 0 : weight, 0, explanation, nil)
          @inputs.fetch("relevant_publication")["provenance"] = appearances
        end
      end
      if appearance
        weight = if @publication_context
          0
        else
          @caption_bonus && appearance["relationship"] == "matching_catalog_caption" ? 2 : 1
        end
        factor("catalog_release_appearance", true, weight, 0,
          "MusicBrainz lists this recording in the checked catalog tracklist", nil)
        @inputs.fetch("catalog_release_appearance")["provenance"] = appearance
      end

      # Text narrows discovery. A text-only candidate is still a choice for human review.
      adaptive = @candidate["adaptive_search"]
      if adaptive
        factor("adaptive_search", true, 0, 0, "Found through a broader search; verify the title qualifier and version before confirming", nil)
        @inputs.fetch("adaptive_search")["provenance"] = adaptive
      end
      return unless verified || slot || manual || appearance || adaptive || (@inputs["title"]["state"] == "positive" &&
        %w[artist_name artist_identifier].any? { |key| @inputs[key]["state"] == "positive" })

      {
        "recording_mbid" => id, "score" => @inputs.values.sum { |factor| factor.fetch("weight") },
        "version" => version(independent_release_support, appearance), "inputs" => @inputs,
        "provenance" => @candidate.fetch("resolution_candidate_source", "musicbrainz"),
        "source" => { "artist" => @surface.artist, "track" => @surface.track,
          "album" => @surface.album, "claims" => source_claims },
        "catalog" => @candidate.slice("title", "artist-credit", "length", "disambiguation", "video")
      }.tap { |result| result["local_release_context"] = context if context }
    end

    private

    def title_match_or_mastering?(interpretation)
      @inputs.dig("title", "state") == "positive" &&
        (!interpretation || TitleInterpretation.mastering_only?(interpretation) ||
          @inputs.dig("version", "state") == "positive")
    end

    def version(independent_release_support, appearance)
      return CONTEXT_VERSION if @publication_context
      return "recording-ranking-v3-structured-title" if @discovery && @evidence["title_interpretation"]
      return SOURCE_HINTS_VERSION if @source_hints
      return "recording-ranking-v1-release-discovery-v2" if appearance && !@caption_bonus
      return "recording-ranking-v1-release-discovery-v1" if appearance || @typographic_match
      return "recording-ranking-v1-local-release-v1" if independent_release_support

      VERSION
    end

    def factor(key, match, positive, negative, support, conflict)
      @inputs[key] = case match
      when true then { "state" => "positive", "weight" => positive, "explanation" => support }
      when false then { "state" => "contradictory", "weight" => negative, "explanation" => conflict }
      else { "state" => "unavailable", "weight" => 0 }
      end
    end

    def comparable(first, second)
      return if first.blank? || second.blank?

      previous = first.unicode_normalize.downcase.squish == second.unicode_normalize.downcase.squish
      return previous unless @discovery

      match = DiscoveryTitle.match?(first, second)
      @typographic_match ||= match && !previous
      match
    end

    def musical_versions(interpretation)
      Array(interpretation&.fetch("descriptors")).select { |item| item["kind"] == "version" }.pluck("name").uniq
    end

    def structured_version_match(interpretation, observed, candidate)
      candidate_names = candidate.pluck("name").uniq
      return false if @candidate["video"] == true || (candidate_names - observed).any?
      return if observed.empty? || (observed - candidate_names).any?

      # Matching types alone cannot establish a particular concert, remix or take.
      qualified = interpretation.fetch("descriptors").select { |item| item["kind"] == "version" && (item["text"].downcase != item["name"] || item["name"] == "alternate take") }
      return if qualified.any? { |item| candidate.none? { |other| TitleInterpretation.version_qualifier_match?(item, other) } }

      true
    end

    def versions(text)
      text.to_s.scan(VERSION_MARKERS).flatten.map(&:downcase).uniq.sort
    end
  end
end
