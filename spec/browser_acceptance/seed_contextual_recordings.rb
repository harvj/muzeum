require "json"

abort "Disposable archive database required" unless ENV.fetch("DATABASE_URL").end_with?("/muzeum_browser_acceptance")
owner = Scrobble.find(293137).user
birthday = RecordingResolution::Surface.find_by!(lastfm_account_id: owner.source_account.id, track: "Birthday - 2012 Remaster")
group = RecordingResolution::Group.find_by!(surface_id: birthday.id)
retained = RecordingResolution::Assessment.where(group_id: group.id).order(id: :desc).first!.evidence
base_id = "d550f756-9e71-3e6b-8492-84a37154c10f"
base = RecordingResolution::ReleaseProvenance.editions(retained).find { |edition| edition.data["id"] == base_id }
import = CatalogImport.create!(kind: "release_construction", state: "imported", entity_id: 0, due_at: Time.current)
provenance = Struct.new(:provenance).new([])
Release.transaction { CanonicalCatalog::Store.new(import, provenance).release(base.data, base.slots, strict_collection: true) }

cases = JSON.parse(Rails.root.join("spec/fixtures/recording_resolution/leisure_context.json").read)
cases.each do |entry|
  id = entry.fetch("observation")
  payload = entry.fetch("surface").transform_keys { |key| "#{key}_name" }.merge(entry.dig("evidence", "source_claims"))
  count = id == 293146 ? 20 : 9
  plays = Array.new(count) do |index|
    Scrobble.create!(id: index.zero? ? id : id * 100 + index, played_at: Time.utc(2026, 11, 24, 12) - index.hours,
      user: owner, lastfm_account: owner.source_account, payload:)
  end
  surface = RecordingResolution::Ledger.attach!(plays.first)
  claims = payload.slice(*RecordingResolution::PilotRunner::CLAIM_FIELDS)
  target = RecordingResolution::Group.create!(surface_id: surface.id, version: RecordingResolution::Ledger::VERSION, claims:)
  history = retained.slice("reviewed_adjacent_programs", "reviewed_recording_browses", "requests")
  history = history.merge(entry.fetch("evidence"))
  history["construction_editions"] = (history.fetch("construction_editions") + retained.fetch("construction_editions")).uniq { |edition| edition["id"] }
  prior = RecordingResolution::Assessment.create!(group_id: target.id, version: "workspace-evidence-v4", actor: "fixture",
    digest: Digest::SHA256.hexdigest(history.to_json), evidence: history)
  request = RecordingResolution::Investigation.new(owner, plays.first).request(refresh: true, reassessment: prior)
  CanonicalCatalog::Processor.new(request, session_factory: ->(*) { provenance }).call
  latest = RecordingResolution::Assessment.where(group_id: target.id).order(:id).first(2).last
  abort "Expected an offline contextual assessment" unless latest&.version == RecordingResolution::Assessment::INTERPRETATION_VERSION &&
    latest.evidence["requests"].empty? && latest.evidence.fetch("ranking").first.dig("inputs", "relevant_publication", "weight") == 4
  puts "Observation #{id}: #{count} plays; zero provider requests; #{latest.evidence.fetch('ranking').first.fetch('recording_mbid')} ranked first"
end
