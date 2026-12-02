module CanonicalCatalog
  class ReleaseComparison
    attr_reader :groups, :shared

    def initialize(proposals)
      ordered = proposals.sort_by do |proposal|
        base = proposal.construction.base
        data = base.data
        [ slots(proposal).size, data.fetch("date"),
          proposal.existing && ReviewedConstruction.current_edition(proposal.existing) == data["id"] ? 0 : 1,
          ConfigurationEvidence.content_rating(data["disambiguation"]) == :clean ? 1 : 0,
          data["country"].present? ? 0 : 1, data.fetch("id") ]
      end
      @groups = ConfigurationEvidence.group(ordered) do |proposal, other|
        ConfigurationEvidence.same_program?(proposal.construction.base, other.construction.base)
      end
      @shared = groups.empty? ? [] : slots(groups.first.first).each_with_index.take_while do |_, index|
        groups.map { |group| slots(group.first)[index] }.combination(2).all? do |left, right|
          left && right && left[:source_recording_mbid] == right[:source_recording_mbid]
        end
      end.map(&:first)
    end

    def representatives
      groups.map(&:first)
    end

    def representative_for(edition_id)
      group = groups.find do |members|
        sources(members.first).any? { |source| source["id"] == edition_id }
      end
      group&.first
    end

    def default_for(recording_mbid)
      supported = representatives.select { |proposal| slots(proposal).any? { |slot| slot[:source_recording_mbid] == recording_mbid } }
      standard = supported.select do |proposal|
        data = proposal.construction.base.data
        ConfigurationEvidence.mix(data).nil? && !data["disambiguation"].to_s.match?(/\b(?:clean|edited|deluxe|expanded)\b/i)
      end
      (standard.presence || supported).min_by do |proposal|
        date = EffectiveReleaseDate.new(proposal.construction.base.data.fetch("date"))
        [ date.last_day&.jd || Float::INFINITY, date.first_day&.jd || Float::INFINITY ]
      end || representatives.first
    end

    def changes_for(proposal)
      (@changes ||= comparisons.each_with_object({}) do |(left, right, rows), changes|
        rows.each do |first, second, label|
          changes[[ left.first, first[:track_mbid] ]] ||= label if first
          changes[[ right.first, second[:track_mbid] ]] ||= label if second
        end
      end).select { |(choice, _), _| choice == proposal }.transform_keys(&:last)
    end

    def sources(proposal)
      proposal.construction.appearances.select { |edition| edition["supports_base_configuration"] }
    end

    def comparisons
      groups.group_by { |group| group.first.construction.base.data.dig("release-group", "id") }.values.flat_map do |configurations|
        anchor = configurations.first
        configurations.drop(1).map do |group|
          [ anchor, group, align(slots(anchor.first).drop(shared.size), slots(group.first).drop(shared.size)) ]
        end
      end
    end

    private

    def slots(proposal)
      proposal.construction.base.slots
    end

    def align(left, right)
      matches = left.map { |first| right.map { |second| first[:source_recording_mbid] == second[:source_recording_mbid] } }
      scores = Array.new(left.size + 1) { Array.new(right.size + 1, 0) }
      (left.size - 1).downto(0) do |i|
        (right.size - 1).downto(0) do |j|
          scores[i][j] = matches[i][j] ? 1 + scores[i + 1][j + 1] : [ scores[i + 1][j], scores[i][j + 1] ].max
        end
      end

      pairs = []
      i = j = 0
      while i < left.size && j < right.size
        if matches[i][j]
          pairs << [ i, j ]
          i += 1
          j += 1
        elsif scores[i + 1][j] >= scores[i][j + 1]
          i += 1
        else
          j += 1
        end
      end

      start_left = start_right = 0
      (pairs + [ [ left.size, right.size ] ]).flat_map do |next_left, next_right|
        left_gap, right_gap = left[start_left...next_left], right[start_right...next_right]
        changes = Array.new([ left_gap.size, right_gap.size ].max) do |offset|
          first, second = left_gap[offset], right_gap[offset]
          moved = (first && right.any? { |track| first[:source_recording_mbid] == track[:source_recording_mbid] }) ||
            (second && left.any? { |track| second[:source_recording_mbid] == track[:source_recording_mbid] })
          label = if first && second && TrackComparison.compare(first, second) == :uncertain
            "Identity uncertain"
          elsif moved
            "Reordered"
          elsif first && second
            "Substituted"
          else
            first ? "Removed" : "Inserted"
          end
          [ first, second, label ]
        end
        start_left, start_right = next_left + 1, next_right + 1
        changes
      end
    end
  end
end
