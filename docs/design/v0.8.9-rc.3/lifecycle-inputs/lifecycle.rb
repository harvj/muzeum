abort "Disposable catalog required" unless ENV.fetch("DATABASE_URL").end_with?("/muzeum_browser_acceptance")
observation = Scrobble.find(293232)
surface = RecordingResolution::Surface.find_by!(lastfm_account_id: observation.lastfm_account_id, artist: "Interpol", album: "Interpol", track: "Success")
group = RecordingResolution::Group.find_by!(surface_id: surface.id)
request = CatalogImport.latest(RecordingResolution::Investigation::KIND, group.id)
status = ARGV.fetch(0)
abort "Expected active disposable investigation" unless request.active? && %w[refreshing retry incomplete imported].include?(status)
case status
when "refreshing"
  request.update!(state: "refreshing", lease_until: 1.minute.from_now, lease_token: SecureRandom.hex(16))
when "retry"
  SolidQueue::Job.where(class_name: "CanonicalCatalogJob").where("arguments::jsonb -> 'arguments' -> 0 = CAST(? AS jsonb)", request.id.to_s).destroy_all
  request.update!(state: "pending", due_at: 1.minute.from_now, lease_until: nil, lease_token: nil, failure: "MusicBrainz temporarily unavailable (HTTP 503).")
  request.dispatch
else
  request.update!(state: status, lease_until: nil, lease_token: nil, failure: ("MusicBrainz HTTP 503 during release verification." if status == "incomplete"))
end
Turbo::StreamsChannel.broadcast_refresh_to(request, method: :morph, scroll: :preserve)
# A one-shot runner must drain Solid Cable's batched background writer before exit.
ActionCable.server.pubsub.shutdown
