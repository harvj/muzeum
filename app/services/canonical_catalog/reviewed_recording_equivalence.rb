module CanonicalCatalog
  class ReviewedRecordingEquivalence
    Choice = Data.define(:source_edition, :reference, :position, :source, :target)

    def self.choices(assessment, source_id)
      return [] if Recording.exists?(mbid: source_id) || RecordingSourceDecision.heads([ source_id ])[source_id]

      editions = Array(assessment.evidence["construction_editions"]).filter_map do |data|
        next unless Edition.collection_context?(data) && !Edition.mispressing?(data)

        Edition.new(data, Store.mbid!(data["id"]))
      rescue Store::Unverified
        nil
      end

      editions.group_by { |edition| edition.data.dig("release-group", "id") }.values.flat_map do |group|
        Construction.originals(group).flat_map do |reference|
          group.filter_map do |appearance|
            position = appearance.slots.index { |slot| slot.dig(:recording, "id") == source_id }
            next unless position && appearance.slots.count { |slot| slot.dig(:recording, "id") == source_id } == 1

            left = appearance.slots[position]
            right = reference.slots[position]
            next unless right && plausible?(left, right)

            target = right.fetch(:recording)
            next if RecordingSourceDecision.heads([ target.fetch("id") ])[target.fetch("id")]

            Choice.new(appearance, reference, position + 1, left.fetch(:recording), target)
          end
        end
      end.sort_by { |choice| [ choice.reference.data.fetch("date"), (choice.reference.slots.size - choice.source_edition.slots.size).abs,
        choice.source_edition.data.fetch("date"), choice.source_edition.data.fetch("id") ] }
        .uniq { |choice| choice.reference.data.fetch("id") }
    end

    def self.plausible?(left, right)
      sources = [ left.fetch(:recording), right.fetch(:recording) ]
      return false unless TrackComparison.compare(left, right) == :uncertain
      return false unless TrackComparison.caption_key(left[:title]) == TrackComparison.caption_key(right[:title])
      return false unless TrackComparison.credits(left).present? && TrackComparison.credits(left) == TrackComparison.credits(right)

      sources.all? do |source|
        source["video"] != true && source["disambiguation"].blank? &&
          !source.fetch("title").match?(RecordingResolution::Evaluator::VERSION_MARKER)
      end
    end
  end
end
