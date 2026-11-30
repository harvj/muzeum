abort "Disposable archive database required" unless ENV.fetch("DATABASE_URL").end_with?("/muzeum_browser_rc093_release")

class DisposableProgressSession < RecordingResolution::ProviderSession
  private

  def fetch(_provider, _path, _params, _headers)
    [ 200, {}, '{"count":0,"recordings":[]}' ]
  end
end

def wait_for_probe(name)
  path = File.join(ENV.fetch("MUZEUM_BROWSER_WORK"), name)
  150.times do
    return if File.exist?(path)

    sleep 0.2
  end
  abort "Progress browser probe timed out"
end

work = CatalogImport.where("context ->> 'observation_id' = '299903'").sole
session = DisposableProgressSession.new(work, work.lease_token, catalog: true)
wait_for_probe("check-first-result")
session.get(:musicbrainz, "/ws/2/recording", params: { fmt: "json", query: "disposable progress one" })
session.get(:musicbrainz, "/ws/2/recording", params: { fmt: "json", query: "disposable progress one" })
wait_for_probe("check-second-result")
session.get(:musicbrainz, "/ws/2/recording", params: { fmt: "json", query: "disposable progress two" })
wait_for_probe("finish-progress")
work.update!(state: "imported", lease_token: nil, lease_until: nil)
Turbo::StreamsChannel.broadcast_refresh_to(work, method: :morph, scroll: :preserve)
