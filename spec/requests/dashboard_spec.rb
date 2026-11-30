require "rails_helper"
require "tmpdir"
require Rails.root.join("lib/muzeum_publication_receipt")
require_relative "../support/oidc_flow"
require_relative "../support/archive_scale"

RSpec.describe "Listening archive", type: :request do
  include OidcFlow
  include ArchiveScale
  before { prepare_oidc; finish_oidc }
  after { restore_oidc }

  it "distinguishes a Last.fm service error from connectivity and shows the scheduled retry once" do
    stub_const("ENV", ENV.to_h.merge("LASTFM_SYNC_ENABLED" => "1"))
    user = User.find_by!(oidc_subject: @subject)
    account = LastfmAccount.associate!(user, "source-status")
    retry_at = 5.minutes.from_now
    message = "Source synchronization paused; retry and source evidence retained."
    account.update!(sync_enabled: true, next_poll_at: retry_at, last_error: message)
    run = account.import_runs.create!(user:, source_username: account.username, upper_bound: Time.current.to_i,
      status: :paused, retry_at:, failure_kind: "Clients::NetworkError", last_error: message)
    fields = { import_run: run, lastfm_account: account, page_number: 1, upper_bound: run.upper_bound,
      requested_at: Time.current, error_class: "Clients::NetworkError" }
    SourceFetch.create!(**fields, outcome: "provider_error")

    get archive_path
    expect(response.body).to include("Last.fm service error", "Next automatic retry", retry_at.utc.iso8601)
    expect(response.body).not_to include(message)

    SourceFetch.create!(**fields, outcome: "transport_error")
    account.update!(sync_enabled: false)
    get archive_path
    expect(response.body).to include("Muzeum could not reach Last.fm")
    expect(response.body).not_to include("Last.fm service error", "Next automatic retry")
  end

  it "associates only the authenticated user after public username validation" do
    stub_request(:get, /ws.audioscrobbler.com/).to_return(body: '<lfm status="ok"><user><name>Listener</name></user></lfm>')
    stub_const("ENV", ENV.to_h.merge("LASTFM_API_KEY" => "test-key"))
    patch lastfm_account_path, params: { lastfm_username: "Listener", user_id: 999 }
    expect(User.find_by!(oidc_subject: @subject).lastfm_username).to eq("Listener")
    post imports_path
    run = ImportRun.last
    expect(run.source_username).to eq("Listener")
    expect(run.upper_bound).to be_present
    expect { post imports_path }.not_to change(ImportRun, :count)
  end

  it "handles invalid names and upstream outages without changing the association" do
    patch lastfm_account_path, params: { lastfm_username: "../bad" }
    expect(User.last.lastfm_username).to be_nil
    stub_const("ENV", ENV.to_h.merge("LASTFM_API_KEY" => "test-key"))
    stub_request(:get, /ws.audioscrobbler.com/).to_return(status: 503)
    patch lastfm_account_path, params: { lastfm_username: "someone" }
    expect(User.last.lastfm_username).to be_nil
  end

  it "recognizes delayed publication on the next request and hides a mismatched tag" do
    Dir.mktmpdir do |directory|
      path = Pathname(directory).join("PUBLISHED_RELEASE")
      sha = "a" * 40
      allow(Rails.configuration.x).to receive(:published_release_path).and_return(path)
      allow(Rails.configuration.x).to receive(:running_revision).and_return(sha)

      get archive_path
      expect(Nokogiri::HTML(response.body).at_css(".site-footer").text).not_to include("Muzeum v")

      path.write("#{sha} v0.2.1\n")
      get archive_path
      expect(Nokogiri::HTML(response.body).at_css(".site-footer").text).to include("Muzeum v0.2.1")

      path.write("#{'b' * 40} v0.2.2\n")
      get archive_path
      expect(Nokogiri::HTML(response.body).at_css(".site-footer").text).not_to include("Muzeum v")
    end
  end

  it "renders the same running candidate before and after exact artifact publication" do
    records = JSON.parse(Rails.root.join("spec/fixtures/files/application_shell/v2-release-identity.json").read).fetch("records")
    identity = records.fetch("rc2").merge("application" => "muzeum")
    publication = records.fetch("final").merge("candidate" => identity)
    Dir.mktmpdir do |directory|
      path = Pathname(directory)
      first = path.join("first").tap(&:mkdir)
      second = path.join("second").tap(&:mkdir)
      current = path.join("current")
      current.make_symlink(first)
      first.join("ARTIFACT_IDENTITY.json").write(identity.to_json)
      second.join("ARTIFACT_IDENTITY.json").write(records.fetch("rc1").merge("application" => "muzeum").to_json)
      receipts = path.join("receipts").tap(&:mkdir)
      running = MuzeumArtifactIdentity.boot(current.realpath, revision: identity.fetch("source_sha"), receipts:)
      allow(Rails.configuration.x).to receive(:release_identity).and_return(running)

      get archive_path
      expect(response.body).to include("Muzeum v0.26.0-rc.2")
      expect(Nokogiri::HTML(response.body).at_css('.site-footer a[href="https://harvj.com/"]').text).to eq("Jim Harvey")
      current.unlink
      current.make_symlink(second)
      get archive_path
      expect(response.body).to include("Muzeum v0.26.0-rc.2")

      receipt = MuzeumPublicationReceipt.write!(receipts, publication)
      get archive_path
      expect(response.body).to include("Muzeum v0.26.0</span>")
      expect(response.body).not_to include("v0.26.0-rc.2")
      receipt.unlink
      get archive_path
      expect(response.body).to include("Muzeum v0.26.0</span>")
    end
  end

  it "uses the development label when no deployed artifact is bound" do
    allow(Rails.configuration.x).to receive(:development_release_label).and_return("v0.7.2-dev")
    get archive_path
    expect(response.body).to include("Muzeum v0.7.2-dev")
  end

  it "uses the packaged version only for the running revision before publication" do
    Dir.mktmpdir do |directory|
      reviewed = Pathname(directory).join("REVIEWED_RELEASE")
      sha = "a" * 40
      allow(Rails.configuration.x).to receive(:reviewed_release_path).and_return(reviewed)
      allow(Rails.configuration.x).to receive(:running_revision).and_return(sha)
      reviewed.write("#{sha} v0.3.4\n")
      get archive_path
      expect(response.body).to include("Muzeum v0.3.4")
      allow(Rails.configuration.x).to receive(:running_revision).and_return("b" * 40)
      get archive_path
      expect(response.body).not_to include("Muzeum v0.3.4")
    end
  end

  it "computes statistics from only the user's persisted observations" do
    user = User.find_by!(oidc_subject: @subject)
    LastfmAccount.associate!(user, "stats-fixture")
    user.scrobbles.create!(played_at: Time.utc(2020), payload: { artist_name: "Artist", album_name: "Album", track_name: "Track" })
    user.scrobbles.create!(played_at: Time.utc(2021), payload: { artist_name: "Artist", album_name: "", track_name: "Other" })
    other = User.create!(lastfm_username: "other")
    other.scrobbles.create!(played_at: Time.utc(1999), payload: { artist_name: "Private Artist" })
    get archive_summary_path
    expect(response.body).to include("01 Jan 2020", "01 Jan 2021", "Observed artists", "Observed albums", "Observed tracks")
    expect(response.body).not_to include("1999", "Private Artist", "User management")
    expect(response.body).to include("harvj-session")
    expect(controller.instance_variable_get(:@artists)).to eq(1)
    expect(controller.instance_variable_get(:@albums)).to eq(1)
    expect(controller.instance_variable_get(:@tracks)).to eq(2)
  end

  it "reuses source statistics until an observation is appended, without caching archive access" do
    user = User.find_by!(oidc_subject: @subject)
    LastfmAccount.associate!(user, "summary-cache-fixture")
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    user.scrobbles.create!(played_at: Time.utc(2021), payload: { artist_name: "", album_name: "Album", track_name: "Track" })
    reads = []
    listener = ->(event) { reads << event.payload[:sql] if event.payload[:sql].include?("GROUPING SETS") }
    ActiveSupport::Notifications.subscribed(listener, "sql.active_record") do
      2.times { get archive_summary_path }
      expect(reads.size).to eq(1)
      user.scrobbles.create!(played_at: Time.utc(2020), payload: { album_name: "Album", track_name: "Track" })
      get archive_summary_path
      expect(reads.size).to eq(2)
      expect(controller.instance_variable_get(:@albums)).to eq(2)
      expect(controller.instance_variable_get(:@artists)).to eq(0)
      expect(response.body).to include("01 Jan 2020")
      user.user_lastfm_accounts.active.sole.revoke!
      get archive_summary_path
      expect(reads.size).to eq(2)
      expect(controller.instance_variable_get(:@count)).to eq(0)
    end
  end

  it "bounds each page and dashboard refresh even with a production-sized archive" do
    user = User.find_by!(oidc_subject: @subject)
    LastfmAccount.associate!(user, "archive-scale")
    seed_archive_at_scale(user)
    expect(user.archive_observations.count).to eq(ArchiveScale::SIZE)
    expected = user.archive_observations.order(played_at: :desc, id: :desc).limit(100).ids
    expect(Scrobble.find(expected[49]).played_at).to eq(Scrobble.find(expected[50]).played_at)
    statements = []
    capture = ->(event) { statements << event.payload.fetch(:sql) if event.payload.fetch(:sql).include?('"scrobbles"') }

    ActiveSupport::Notifications.subscribed(capture, "sql.active_record") do
      get archive_path
      first = Nokogiri::HTML(response.body)
      expect(first.at_css(%(a[href="#{archive_summary_path}"]))["data-turbo-prefetch"]).to eq("false")
      expect(first.css("h1")).to be_empty
      expect(first.css(".play-row th a").map { |link| link["href"].split("?").first }).to eq(expected.first(50).map { |id| resolution_surface_path(id) })
      older = first.at_xpath('//a[text()="Older plays"]')["href"]
      get older
      second = Nokogiri::HTML(response.body)
      expect(second.css(".play-row th a").map { |link| link["href"].split("?").first }).to eq(expected.last(50).map { |id| resolution_surface_path(id) })
      expect(second.at_css("#archive_dashboard")["data-dashboard-sync-version-value"]).to eq("")
      get dashboard_updates_path, headers: { "Accept" => "text/vnd.turbo-stream.html" }
      expect(response).to have_http_status(:ok)
    end

    reads = statements.grep(/SELECT .*FROM (?:"scrobbles"|jsonb_to_recordset)/)
    expect(reads.size).to be <= 11
    expect(reads.grep(/FROM jsonb_to_recordset.* JOIN .*resolution_grant/).size).to eq(3)
    expect(reads.grep(/ORDER BY "scrobbles"."played_at" DESC, "scrobbles"."id" DESC LIMIT/).size).to eq(3)
    expect(reads).not_to include(a_string_matching(/COUNT\(|SELECT DISTINCT |OFFSET /i))

    target = Recording.create!(title: "Scoped recording", mbid: SecureRandom.uuid)
    unrelated = Recording.create!(title: "Protected exception", mbid: SecureRandom.uuid)
    play = user.scrobbles.find(expected.first)
    RecordingResolution::Ledger.record!(listener: user, scrobble: play, scope: :surface, mode: "resolved", reason: "Test", recording: target)
    inherited = user.scrobbles.create!(played_at: 1.day.ago, payload: play.payload)
    RecordingResolution::Ledger.record!(listener: user, scrobble: play, scope: :scrobble, mode: "resolved", reason: "Test", recording: unrelated)
    expect(RecordingResolution::Ledger.for_recordings(user, target.id).ids).to eq([ inherited.id ])
    expect(RecordingResolution::Ledger.for_recordings(user, unrelated.id).ids).to eq([ play.id ])
    user.user_lastfm_accounts.active.sole.revoke!
    expect(RecordingResolution::Ledger.for_recordings(user, target.id)).to be_empty
  end

  it "navigates over filtered gaps using browser-local date boundaries, including DST" do
    user = User.find_by!(oidc_subject: @subject)
    LastfmAccount.associate!(user, "archive-dates")
    cookies[:plays_time_zone] = "America/Los_Angeles"
    [
      [ "Listen late", Time.utc(2026, 3, 9, 6, 59) ],
      [ "Listen next", Time.utc(2026, 3, 9, 7) ],
      [ "Unrelated", Time.utc(2026, 3, 7, 18) ],
      [ "Listen previous", Time.utc(2026, 3, 5, 18) ]
    ].each do |title, played_at|
      user.scrobbles.create!(played_at:, payload: { track_name: title })
    end

    get archive_path(q: "Listen", date: "2026-03-08")
    doc = Nokogiri::HTML(response.body)
    expect(doc.css(".play-recording").map { |row| row.text.strip }).to eq([ "Listen late", "Listen previous" ])
    expect(doc.at_xpath('//a[text()="Prev" and @aria-label="Previous listening day"]')["href"]).to include("date=2026-03-05", "q=Listen")
    expect(doc.at_xpath('//a[text()="Next" and @aria-label="Next listening day"]')["href"]).to include("date=2026-03-09", "q=Listen")

    get archive_path(q: "Listen", date: "2026-03-06")
    doc = Nokogiri::HTML(response.body)
    expect(doc.css(".play-recording").map { |row| row.text.strip }).to eq([ "Listen previous" ])
    expect(doc.at_xpath('//a[text()="Next" and @aria-label="Next listening day"]')["href"]).to include("date=2026-03-08")
  end

  it "remembers Unresolved and returns to a filtered archive after the shared surface is resolved" do
    user = User.find_by!(oidc_subject: @subject)
    LastfmAccount.associate!(user, "archive-unresolved")
    payload = { artist_name: "Test artist", album_name: "Original", track_name: "Shared title" }
    plays = 52.times.map { |index| user.scrobbles.create!(played_at: Time.utc(2026, 3, 9, 12, index), payload:) }
    older = user.scrobbles.create!(played_at: Time.utc(2026, 3, 5, 12), payload: payload.merge(track_name: "Other title"))
    recording = Recording.create!(title: "Shared title", mbid: SecureRandom.uuid)
    RecordingResolution::Ledger.record!(listener: user, scrobble: plays.last, scope: :scrobble,
      mode: "resolved", reason: "Explicit play assignment", recording:)

    get archive_path(q: "title", date: "2026-03-09", resolution: "unresolved")
    doc = Nokogiri::HTML(response.body)
    expect(doc.at_css(".plays-resolution-toggle")["aria-pressed"]).to eq("true")
    links = doc.css(".play-recording a").map { |link| link["href"].split("?").first }
    expect(links.size).to eq(50)
    expect(links.first).to eq(resolution_surface_path(plays[-2]))
    expect(links).not_to include(resolution_surface_path(plays.last))
    get artists_path
    get archive_path
    expect(Nokogiri::HTML(response.body).at_css(".plays-resolution-toggle")["aria-pressed"]).to eq("true")

    get archive_path(q: "Shared", date: "2026-03-09", before: plays[-5].id)
    get resolution_surface_path(plays.first)
    back = Nokogiri::HTML(response.body).at_xpath('//a[text()="Back to Plays"]')["href"]
    expect(back).to include("q=Shared", "date=2026-03-09", "resolution=unresolved", "before=#{plays[-5].id}")
    RecordingResolution::Ledger.record!(listener: user, scrobble: plays.first, scope: :surface,
      mode: "resolved", reason: "Shared surface assignment", recording:)
    get back
    expect(response.body).to include("No unresolved plays match this view.")
    expect(Nokogiri::HTML(response.body).css(".play-row")).to be_empty
    get archive_path(resolution: "all")
    expect(Nokogiri::HTML(response.body).at_css(".plays-resolution-toggle")["aria-pressed"]).to eq("false")
    expect(RecordingResolution::Ledger.effective(user).find(older.id).effective_recording_id).to be_nil
  end

  it "rejects another account's cursor on the private Archive" do
    other = User.create!(lastfm_username: "other-archive-cursor")
    observation = other.scrobbles.create!(played_at: Time.current, payload: {})
    LastfmAccount.associate!(User.find_by!(oidc_subject: @subject), "reader-archive")
    get archive_path(before: observation.id)
    expect(response).to have_http_status(:not_found)
    get archive_path(before: [ observation.id ])
    expect(response).to have_http_status(:not_found)
  end
end
