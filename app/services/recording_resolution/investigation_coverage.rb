module RecordingResolution
  module InvestigationCoverage
    def self.incomplete?(evidence)
      return false unless evidence

      search = evidence["search"] || {}
      return true if evidence["partial"] || evidence["version_coverage_gap"] || Array(evidence["reasons"]).include?("incomplete_search") ||
        Array(evidence["recording_search_failures"]).any? || Array(evidence["release_lookup_errors"]).any? ||
        evidence["pending_original_group"].present? || Array(evidence["pending_album_editions"]).any? ||
        (search["count"] && search["returned"] && search["returned"] < search["count"])

      candidates = Workspace.candidate_evidence(evidence)
      return search["count"] != 0 || search["returned"] != 0 if candidates.empty?

      histories = evidence.fetch("recording_publications", {})
      histories.values.none? { |history| history["verified_recording"].present? } ||
        histories.values.any? do |history|
          history["pending"] || history["appearance_browse_incomplete"] || history["optional_error"] ||
            Array(history["pending_groups"]).any?
        end
    end
  end
end
