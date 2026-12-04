require "rails_helper"
require_relative "../support/oidc_flow"
require_relative "../support/discovery_replay"

RSpec.describe "MusicBrainz contribution", type: :request do
  include OidcFlow

  before { prepare_oidc }
  after { restore_oidc }

  it "prepares an ordered release editor seed and leaves canonical admission untouched" do
    finish_oidc
    user = User.find_by!(oidc_subject: @subject)
    account = LastfmAccount.associate!(user, "contribution-listener")
    play = Scrobble.create!(user:, lastfm_account: account, played_at: Time.current.change(usec: 0), payload: {
      "artist_name" => "An Example Band", "track_name" => "An Example Track (Live)", "album_name" => "Example Session"
    })
    get contribution_resolution_surface_path(play)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Add to MusicBrainz", "Retrieve release")

    expect do
      post prepare_contribution_resolution_surface_path(play), params: { contribution: {
        title: "Example Session", artist: "An Example Band", date: "2026-10", type: "Single", format: "Digital Media",
        source: "https://example.com/releases/live", tracklist: "An Example Track (Live) | 3:52\nAnother Track (Live) | 5:27"
      } }
    end.to change(MusicbrainzContributionDraft, :count).by(1)
    expect(response).to have_http_status(:see_other)
    follow_redirect!
    post submit_contribution_resolution_surface_path(play), params: { draft: MusicbrainzContributionDraft.last.id }
    expect(response.body).to include("https://musicbrainz.org/release/add", 'name="mediums.0.track.1.length"', 'value="5:27"', 'name="redirect_uri"')
    expect(response.body).not_to include('name="events.0.date.day"')
    expect do
      post retrieve_contribution_resolution_surface_path(play), params: {
        source: "https://open.spotify.com/album/5Ln7qNfcRg8pXZnb3p76Fd?si=fixture"
      }
    end.to change(MusicbrainzContributionDraft, :count).by(1)
    follow_redirect!
    expect(response.body).to include("Fontaines D.C. - Spotify Live Room", "3:52", "5:27")
    expect(RecordingResolution::Decision.count).to eq(0)
  end
  it "retries a delayed release and resolves once from a signed return with explicit consent" do
    finish_oidc
    user = User.find_by!(oidc_subject: @subject)
    account = LastfmAccount.associate!(user, "contribution-callback")
    payload = { artist_name: "Fixture Artist", track_name: "Live Example (Live) - Fixture Session", album_name: "Fixture Session" }
    play = Scrobble.create!(user:, lastfm_account: account, played_at: Time.current.change(usec: 0), payload:)
    second = Scrobble.create!(user:, lastfm_account: account, played_at: play.played_at - 1.minute, payload:)
    artist, recording, track, edition, group = Array.new(5) { SecureRandom.uuid }
    credit = [ { "name" => "Fixture Artist", "artist" => { "name" => "Fixture Artist", "id" => artist } } ]
    recorded = { "id" => recording, "title" => "Live Example (live)", "length" => 232_000, "artist-credit" => credit }
    published = { "id" => edition, "title" => "Fixture Session", "date" => "2026-11-10", "status" => "Official",
      "artist-credit" => credit, "release-group" => { "id" => group, "title" => "Fixture Session",
        "primary-type" => "Single", "first-release-date" => "2026-11-10" },
      "media" => [ { "position" => 1, "format" => "Digital Media", "track-count" => 1,
        "tracks" => [ { "id" => track, "position" => 1, "title" => "Live Example (live)", "length" => 232_000, "recording" => recorded } ] } ] }
    draft = MusicbrainzContributionDraft.create!(user:, scrobble: play, fields: { title: "Fixture Artist - Fixture Session", artist: "Fixture Artist",
      artist_mbid: artist, date: "2026-11-10", type: "Single", format: "Digital Media", tracklist: "Live Example (Live) - Fixture Session | 3:52" })
    post submit_contribution_resolution_surface_path(play), params: { draft: draft.id, resolve_matching: "1" }
    expect(CatalogImport.count).to eq(0)
    callback = URI.parse(Nokogiri::HTML(response.body).at_css('input[name="redirect_uri"]')["value"])
    callback.query = [ callback.query, "release_mbid=#{edition}" ].join("&")

    2.times { get callback.request_uri }
    work = CatalogImport.sole
    releases = {}
    provider = DiscoveryReplay::Session.new({ "releases" => releases, "searches" => {},
      "collections" => { group => [ published.except("media") ] }, "recording_releases" => { recording => [ published.except("media") ] } },
      { "verified_recording" => recorded, "candidates" => [], "release_search" => "" })
    provider.define_singleton_method(:current_request) { { "endpoint" => paths.last } }
    processor = -> { CanonicalCatalog::Processor.new(work.reload, session_factory: ->(*) { provider }).call }
    processor.call
    expect(work.reload).to have_attributes(state: "pending", attempts: 1)
    expect(RecordingResolution::Decision.count).to eq(0)

    shown = published.deep_dup
    shown.dig("media", 0, "tracks", 0)["length"] = 234_000
    releases[edition] = shown
    work.update!(due_at: 1.second.ago)
    processor.call
    expect(work.reload.state).to eq("incomplete")
    get contribution_resolution_surface_path(play, draft: draft.id)
    page = Nokogiri::HTML(response.body)
    sections = page.css(".contribution-publication")
    expect(sections.map { |section| section.at_css("h2").text }).to eq([ "Review the prepared release", "Returned publication" ])
    expect(sections.map { |section| section.at_css("p").text.squish }).to eq([ "Fixture Artist - Fixture Session · Fixture Artist", "Fixture Session · Fixture Artist" ])
    expect(sections.map { |section| section.at_css(".compact-meta").text }).to eq([ "2026-11-10 · Single · Digital Media", "2026-11-10 · Single · Digital Media" ])
    expect(sections.map { |section| section.css("ol.review-tracks li span:last-child").map(&:text) }).to eq([ [ "3:52" ], [ "3:54" ] ])
    expect(response.body).to include("Accept corrections and resolve matching plays", "Resume verification", "Resume with a release link")

    approval_form = page.at_css('input[name="accept_correction"]').ancestors("form").first
    approval = approval_form.css("input[type=hidden]").to_h { |input| [ input["name"], input["value"] ] }
    previous_work = work
    expect {
      post approval_form["action"], params: approval
    }.to change(CatalogImport, :count).by(1)
    work = CatalogImport.last
    expect(work.context).to include("contribution_scope" => "surface")
    expect {
      post resume_contribution_resolution_surface_path(play), params: { draft: draft.id, previous_work: previous_work.id }
    }.not_to change(CatalogImport, :count)

    work.update!(due_at: 1.second.ago)
    processor.call
    expect(work.reload).to have_attributes(state: "imported", failure: nil)
    expect(work.context["contribution_resolved"]).to eq(true)
    expect(RecordingResolution::Decision.count).to eq(1)
    expect(Release.sole.catalog_track_slots.count).to eq(1)
    expect(Song.count).to eq(1)
    expect(RecordingResolution::Ledger.effective(user).where(id: [ play.id, second.id ]).map(&:effective_recording_id))
      .to eq([ Recording.sole.id, Recording.sole.id ])
    expect { get callback.request_uri }.not_to change(CatalogImport, :count)
  end

  it "offers direct admission during incomplete research and keeps contribution under other review actions" do
    finish_oidc
    user = User.find_by!(oidc_subject: @subject)
    account = LastfmAccount.associate!(user, "contribution-visibility")
    play = Scrobble.create!(user:, lastfm_account: account, played_at: Time.current.change(usec: 0),
      payload: { artist_name: "Fixture Artist", track_name: "Unknown Track", album_name: "Fixture Album" })
    surface = RecordingResolution::Ledger.attach!(play)
    group = RecordingResolution::Group.create!(surface_id: surface.id, claims: {}, version: RecordingResolution::Ledger::VERSION)
    evidence = { "candidates" => [], "reasons" => [], "search" => { "count" => 0, "returned" => 0 } }
    RecordingResolution::Assessment.create!(group_id: group.id,
      version: RecordingResolution::Assessment::INTERPRETATION_VERSION, digest: SecureRandom.hex(32), actor: "fixture", evidence:)
    work = CatalogImport.create!(kind: RecordingResolution::Investigation::KIND, entity_id: group.id, due_at: Time.current)

    [
      { state: "pending", due_at: Time.current },
      { state: "pending", due_at: 5.minutes.from_now },
      { state: "refreshing", lease_until: 1.minute.from_now, lease_token: SecureRandom.uuid },
      { state: "incomplete", lease_until: nil, lease_token: nil },
      { state: "failed" }
    ].each do |state|
      work.update!(state)
      get resolution_surface_path(play)
      page = Nokogiri::HTML(response.body)
      expect(page.at_css("#review-candidates > .resolution-actions form[action*='/independent_publication']").text).to include("Add to Muzeum")
      expect(page.css("form[action*='/contribution']").size).to eq(1)
      expect(page.at_css("details form[action*='/contribution']")).to be_present
    end
    work.update!(state: "imported")
    get resolution_surface_path(play)
    page = Nokogiri::HTML(response.body)
    expect(page.at_css("#review-candidates > .resolution-actions form[action*='/independent_publication']").text).to include("Add to Muzeum")
    expect(page.css("form[action*='/contribution']").size).to eq(1)
    expect(page.at_css("details form[action*='/contribution']").text).to include("Add to MusicBrainz")
    RecordingResolution::Assessment.create!(group_id: group.id,
      version: RecordingResolution::Assessment::INTERPRETATION_VERSION, digest: SecureRandom.hex(32), actor: "fixture",
      evidence: evidence.merge("candidates" => [ { "id" => SecureRandom.uuid, "title" => "Unknown Track",
        "artist-credit" => [ { "name" => "Fixture Artist" } ] } ], "search" => { "count" => 1, "returned" => 1 }))
    get resolution_surface_path(play)
    page = Nokogiri::HTML(response.body)
    expect(page.at_css(".investigation-progress li[aria-current=true]").text).to eq("Investigation incomplete")
    expect(page.at_css("#review-candidates > .resolution-actions form[action*='/contribution']")).to be_nil
    expect(page.at_css("details form[action*='/contribution']")).to be_present
    RecordingResolution::Assessment.create!(group_id: group.id,
      version: RecordingResolution::Assessment::INTERPRETATION_VERSION, digest: SecureRandom.hex(32), actor: "fixture",
      evidence: evidence.merge("reasons" => [ "incomplete_search" ]))
    get resolution_surface_path(play)
    expect(Nokogiri::HTML(response.body).at_css("#review-candidates > .resolution-actions form[action*='/contribution']")).to be_nil
    expect(Nokogiri::HTML(response.body).at_css("details form[action*='/contribution']").text).to include("Add to MusicBrainz")
    get contribution_resolution_surface_path(play)
    expect(response).to have_http_status(:ok)
  end
end
