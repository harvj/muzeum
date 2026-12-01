module CanonicalCatalog
  class ReviewedPublication
    REVIEWS = JSON.parse(Rails.root.join("config/reviewed_catalog_publications.json").read).freeze

    def self.edition_label(edition, recording)
      REVIEWS.each_value do |review|
        match = review.fetch("additional").find { |row| row["edition"] == edition && row["recording"] == recording }
        return match.fetch("label") if match
      end

      nil
    end

    attr_reader :related, :additions

    def initialize(construction, evidence)
      @review = REVIEWS[construction.base.data.fetch("id")]
      @additions = []
      unless @review
        build_proposals(construction, evidence)
        return
      end

      editions = RecordingResolution::ReleaseProvenance.editions(evidence).index_by { |edition| edition.data.fetch("id") }
      @deluxe = editions[@review.fetch("deluxe_edition")]
      return unless @deluxe

      related = @review.fetch("related")
      @related = Edition.new(related, related.fetch("id")) if Edition.original_context?(related)
      @additions = @review.fetch("additional").filter_map do |row|
        edition = editions[row.fetch("edition")]
        next unless edition && Edition.collection_context?(edition.data) &&
          edition.data.dig("release-group", "id") == construction.base.data.dig("release-group", "id")

        slot = edition.slots.find { |item| item[:source_recording_mbid] == row.fetch("recording") }
        next unless slot && construction.base.slots.all? { |base| TrackComparison.compare(slot, base) == :different }

        slot.merge(edition_mbid: edition.data.fetch("id"), appearance_date: edition.data.fetch("date"), label: row.fetch("label"))
      end
    end

    def available?
      related.present? || additions.any?
    end

    def apply!(parent, request, assessment, listener, addition_ids:, related_id:)
      choices = additions.index_by { |slot| slot.fetch(:source_recording_mbid) }
      unless addition_ids.is_a?(Array) && addition_ids.uniq == addition_ids &&
          (addition_ids - choices.keys).empty? && (related_id.blank? || related&.data&.fetch("id") == related_id)
        raise Store::Unverified, "The selected publication is no longer eligible."
      end

      store = Store.new(request, Struct.new(:provenance).new(Array(assessment.evidence["requests"])))
      admitted = choices.values_at(*addition_ids)
      ReleaseHistory.assert_distinct_additions!(parent, admitted)
      if related_id.present?
        store.release(related.data, related.slots, strict_collection: true)
        admitted += related.slots
      end
      choices.values_at(*addition_ids).each do |slot|
        track = store.track_slot(parent, slot.except(:label))
        if parent.catalog_track_slots.base_sequence.exists?(recording_id: track.recording_id) ||
            parent.sibling_releases.joins(:catalog_track_slots).exists?(catalog_track_slots: { recording_id: track.recording_id })
          raise Store::Unverified, "Review the existing release membership before admitting this recording."
        end
      end
      admitted.each { |slot| link_reviewed_source!(slot, assessment, listener) }
    end

    private

    def build_proposals(construction, evidence)
      group = construction.base.data.dig("release-group", "id")
      appearances = ReleaseHistory.checked_appearances("checked_recording_appearances" => construction.appearances)
      histories = evidence.fetch("additional_recording_publications", {})
      groups = appearances.group_by { |appearance| appearance.fetch("comparison_group") }
      @additions = groups.values.filter_map do |options|
        choice = options.sort_by { |item| item.values_at("edition_appearance_date", "edition_mbid") }.find do |item|
          (histories.key?(item["recording_mbid"]) || construction.base.reviewed_standard_program?) &&
            ReleaseHistory.eligible_addition?(evidence, item, group)
        end
        next unless choice

        choice.fetch("source_track").symbolize_keys.merge(edition_mbid: choice.fetch("edition_mbid"),
          appearance_date: choice.fetch("edition_appearance_date"), label: choice.fetch("edition_name"))
      end
      programs = appearances.flat_map { |appearance| ReleaseHistory.programs(evidence, appearance, group) }
        .uniq { |program| program.data.fetch("id") }
      @related = programs.first if programs.one?
    end

    def link_reviewed_source!(slot, assessment, listener)
      target = slot.fetch(:source_recording_mbid)
      return unless @review

      row = @review.fetch("aliases").find { |item| item.fetch("target") == target }
      return unless row

      source = @deluxe.slots.find { |item| item[:source_recording_mbid] == row.fetch("source") }
      return unless source && source[:duration_ms] == row.fetch("source_duration_ms") && slot[:duration_ms] == row.fetch("target_duration_ms")
      return if RecordingSourceDecision.resolve(row.fetch("source"))
      return if CatalogTrackSlot.exists?(source_recording_mbid: row.fetch("source"))

      RecordingSourceDecision.revise!(source: source.fetch(:recording), recording: RecordingSourceDecision.resolve_source(target),
        expected_head: nil, actor: "listener:#{listener.id}", reason: "Reviewed publication and recording evidence",
        assessment_id: assessment.id, sources: @review.fetch("sources"), comparison: row)
    end
  end
end
