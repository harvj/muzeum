module CanonicalCatalog
  class ReleaseHistory
    KIND = "release_history".freeze
    EDITION_LOOKUPS = 5
    RECORDING_LOOKUPS = 4

    def self.latest(tracklist)
      CatalogRevision.where(entity_type: KIND, entity_id: tracklist.release.id)
        .where("evidence @> ?", { reference_revision_id: tracklist.revision.id }.to_json).order(id: :desc).first
    end

    def self.checked_appearances(evidence)
      Array(evidence["checked_recording_appearances"]).flat_map do |edition|
        next [] unless Clients::Musicbrainz::MBID.match?(edition["id"].to_s)

        Array(edition["additional_tracks"]).filter_map do |track|
          id = track["recording_mbid"]
          next unless Clients::Musicbrainz::MBID.match?(id.to_s) && track["title"].present?

          track.merge("edition_mbid" => edition["id"], "edition_name" => edition["title"], "edition_country" => edition["country"],
            "comparison_group" => track["comparison_group"] || id)
        end
      end
    end

    def self.programs(evidence, appearance, release_group)
      history = evidence.dig("additional_recording_publications", appearance.fetch("recording_mbid")) || {}
      Array(history["adjacent_programs"]).filter_map do |data|
        next if data.dig("release-group", "id") == release_group || !Edition.original_context?(data) ||
          Edition.mispressing?(data) || appearance["edition_appearance_date"].blank? || clearly_earlier?(appearance["edition_appearance_date"], data["date"])

        Edition.new(data, Store.mbid!(data["id"]), recording_mbid: appearance.fetch("recording_mbid"))
      rescue Store::Unverified
        nil
      end
    end

    def self.eligible_addition?(evidence, appearance, release_group)
      appearance["source_track"].present? && programs(evidence, appearance, release_group)
        .none? { |program| clearly_earlier?(program.data["date"], appearance["edition_appearance_date"]) }
    end

    def self.clearly_earlier?(date, appearance_date)
      return false if date.blank? || appearance_date.blank?

      precision = [ date.length, appearance_date.length ].min
      date[0, precision] < appearance_date[0, precision]
    end

    def self.review_rows(appearances, evidence, release_group)
      appearances.group_by { |source| TrackComparison.caption_key(source.fetch("title")) }.map do |_, sources|
        identities = sources.group_by { |source| source.fetch("comparison_group") }
        options = identities.flat_map do |_, variants|
          source = variants.select { |item| eligible_addition?(evidence, item, release_group) }
            .min_by { |item| [ item["edition_appearance_date"].to_s, item.fetch("edition_mbid") ] }
          album_choices = source ? [ { source:, program: nil } ] : []
          programs = variants.flat_map do |source|
            programs(evidence, source, release_group).map { |program| { source:, program: } }
          end.uniq { |option| option.fetch(:program).data.fetch("id") }
          album_choices + programs
        end
        { id: sources.first.fetch("comparison_group"), title: sources.first.fetch("title"), sources:, options:,
          identity_count: identities.size }
      end
    end

    def self.assert_distinct_additions!(release, slots)
      existing = release.catalog_track_slots.additional_appearances.includes(:recording).map do |slot|
        { title: slot.title, recording: { "id" => slot.evidence_recording_mbid, "title" => slot.title } }
      end
      distinct = slots.combination(2).all? { |left, right| TrackComparison.compare(left, right) == :different }
      distinct &&= slots.none? do |slot|
        existing.any? do |admitted|
          slot.dig(:recording, "id") != admitted.dig(:recording, "id") &&
            TrackComparison.compare(slot, admitted) != :different
        end
      end
      raise Store::Unverified, "Review the recording identities before admitting overlapping bonus appearances." unless distinct
    end

    def initialize(tracklist, client, session)
      @tracklist, @client, @session = tracklist, client, session
      @previous = self.class.latest(tracklist)&.evidence || {}
      @group = tracklist.release.release_group_mbid
    end

    def call
      id = @tracklist.evidence.fetch("edition_mbid")
      retained = retained_editions(id).index_by { |edition| edition.fetch("id") }
      reference = Edition.new(retained[id] || @client.edition(@session, id, catalog: true), id)
      expected = @tracklist.slots.map { |slot| [ slot.medium, slot.position, slot.evidence_recording_mbid ] }
      actual = reference.slots.map { |slot| [ slot[:medium], slot[:position], slot[:source_recording_mbid] ] }
      raise Store::Unverified, "The verified reference tracklist changed." unless expected == actual && same_collection?(reference.data)

      gaps = []
      retained[id] = reference.data
      references = provider_result(gaps, []) { @client.collection_editions(@session, @group, limit: 25) }
      missing = references.select { |edition| edition["status"] == "Official" && !retained.key?(edition["id"]) && Clients::Musicbrainz::MBID.match?(edition["id"].to_s) }
      missing.sort_by! { |edition| [ -Array(edition["media"]).sum { |medium| medium["track-count"].to_i }, edition["date"].to_s, edition["id"] ] }
      gaps << "More editions are available than this investigation can check." if missing.size > EDITION_LOOKUPS
      missing.first(EDITION_LOOKUPS).each do |row|
        data = provider_result(gaps, nil) { @client.edition(@session, row.fetch("id"), catalog: true) }
        retained[row.fetch("id")] = data if data && data["id"] == row["id"] && same_collection?(data)
      end
      editions = retained.values.filter_map do |data|
        Edition.new(data, data.fetch("id")) if same_collection?(data)
      rescue Store::Unverified => error
        gaps << error.message
        nil
      end
      comparison = Construction.new(editions, base: reference, verified_bases: [ reference ])
      histories = @previous.fetch("additional_recording_publications", {}).dup
      appearances = self.class.checked_appearances("checked_recording_appearances" => comparison.appearances)
      pending = appearances.pluck("recording_mbid").uniq.reject { |mbid| histories[mbid] && !histories[mbid]["incomplete"] }
      gaps << "Some additional recordings still need publication checks." if pending.size > RECORDING_LOOKUPS
      pending.first(RECORDING_LOOKUPS).each do |mbid|
        result = provider_result(gaps, nil) do
          RecordingResolution::RecordingProvenance.new(@client, @session).call(mbid, retained: editions.map(&:data), counterparts: [])
        end
        if result
          previous = histories.fetch(mbid, {})
          result["adjacent_programs"] = (Array(result["adjacent_programs"]) + Array(previous["adjacent_programs"])).uniq { |edition| edition["id"] }
          histories[mbid] = result
        end
      end
      gaps.concat(histories.values.flat_map { |history| Array(history["limitations"]) })
      { "reference_revision_id" => @tracklist.revision.id, "construction_editions" => editions.map(&:data),
        "checked_recording_appearances" => comparison.appearances, "additional_recording_publications" => histories,
        "limitations" => gaps.uniq, "requests" => @session.provenance }
    end

    private

    def retained_editions(id)
      assessment = RecordingResolution::Assessment.where("evidence @> ?", { construction_editions: [ { id: } ] }.to_json)
        .order(id: :desc).first
      (Array(@previous["construction_editions"]) + Array(assessment&.evidence&.fetch("construction_editions", nil))).uniq { |edition| edition["id"] }
    end

    def same_collection?(data)
      Edition.collection_context?(data) && !Edition.mispressing?(data) && data.dig("release-group", "id") == @group
    end

    def provider_result(gaps, fallback)
      yield
    rescue RecordingResolution::ProviderError => error
      raise if error.deferred

      gaps << error.message
      fallback
    rescue Store::Unverified => error
      gaps << error.message
      fallback
    end
  end
end
