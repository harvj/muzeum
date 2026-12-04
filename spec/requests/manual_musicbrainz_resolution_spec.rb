require "rails_helper"
require_relative "../support/oidc_flow"

RSpec.describe "Manual MusicBrainz recording resolution", type: :request do
  include OidcFlow

  before { prepare_oidc }
  after { restore_oidc }

  it "reviews a different-script recording, preserves the original assessment, and learns scoped discovery hints" do
    finish_oidc
    listener = User.find_by!(oidc_subject: @subject)
    account = LastfmAccount.associate!(listener, "manual-identifier-fixture")
    payload = { "artist_name" => "Sample Artist", "album_name" => "English publication", "track_name" => "English title" }
    play = Scrobble.create!(user: listener, lastfm_account: account, played_at: Time.current, payload:)
    surface = RecordingResolution::Ledger.attach!(play)
    group = RecordingResolution::Group.create!(surface_id: surface.id, version: RecordingResolution::Ledger::VERSION, claims: {})
    preceding = RecordingResolution::Assessment.create!(group_id: group.id, version: RecordingResolution::Assessment::INTERPRETATION_VERSION,
      actor: "fixture", digest: SecureRandom.hex(32), evidence: { "candidates" => [], "reasons" => [] })
    artist_id, recording_id, release_id, group_id, track_id = Array.new(5) { SecureRandom.uuid }
    credits = [ { "name" => "試験の歌手", "artist" => { "id" => artist_id, "name" => "試験の歌手" } } ]
    release_group = { "id" => group_id, "title" => "試験の盤", "primary-type" => "Single", "secondary-types" => [], "first-release-date" => "2020-02-02" }
    reference = { "id" => release_id, "title" => "試験の盤", "status" => "Official", "date" => "2020-02-02", "release-group" => release_group }
    recording = { "id" => recording_id, "title" => "試験の曲", "length" => 120_000, "artist-credit" => credits }
    edition = reference.merge("artist-credit" => credits, "media" => [ { "position" => 1, "format" => "Digital Media", "track-count" => 1,
      "tracks" => [ { "id" => track_id, "position" => 1, "number" => "1", "title" => recording["title"], "length" => 120_000, "recording" => recording } ] } ])

    get resolution_surface_path(play)
    expect(response.body).to include("Resolve with MusicBrainz")
    post investigate_resolution_surface_path(play), params: { manual_mbid: "https://musicbrainz.org/release/#{release_id}" }
    expect(flash[:alert]).to include("Recording MBID")
    post investigate_resolution_surface_path(play), params: { manual_mbid: "https://musicbrainz.org/recording/#{recording_id}" }
    work = CatalogImport.where(kind: RecordingResolution::Investigation::KIND).sole
    expect(work.context["preceding_assessment_id"]).to eq(preceding.id)
    provider = double("provider session", provenance: [])
    client = instance_double(Clients::Musicbrainz)
    allow(Clients::Musicbrainz).to receive(:new).and_return(client)
    expect(client).to receive(:verify_recording).with(provider, recording_id, catalog: true, relationships: true)
      .and_return("data" => recording.merge("releases" => [ reference ]))
    allow(client).to receive(:artist_aliases).with(provider, artist_id).and_return([ "Sample Artist" ])
    allow(client).to receive(:recording_releases).with(provider, recording_id, limit: 25).and_return([ reference ])
    allow(client).to receive(:collection_editions).with(provider, group_id, limit: 25).and_return([ reference ])
    allow(client).to receive(:edition).with(provider, release_id, catalog: true).and_return(edition)
    CanonicalCatalog::Processor.new(work, session_factory: ->(*) { provider }).call
    expect(work.reload.state).to eq("imported")
    expect(RecordingResolution::Decision.count).to eq(0)
    get resolution_surface_path(play, candidate: recording_id)
    doc = Nokogiri::HTML(response.body)
    expect(doc.text).to include("Resolution preview", "試験の曲", "試験の盤")
    expect(doc.at_css('input[name="confirm_manual_identifier"]')).to be_present
    form = doc.at_css("#recording-resolution-confirmation")
    fields = Rack::Utils.parse_nested_query(form.css('input[type="hidden"][name]').map do |field|
      URI.encode_www_form_component(field["name"]) + "=" + URI.encode_www_form_component(field["value"].to_s)
    end.join("&"))
    post decide_resolution_surface_path(play), params: fields
    expect(RecordingResolution::Decision.count).to eq(0)

    post decide_resolution_surface_path(play), params: fields.merge(confirm_manual_identifier: "1", confirm_manual_publication: "1")
    expect(flash[:notice]).to eq("Recording decision saved.")
    expect(play.reload.payload).to eq(payload)
    expect(preceding.reload.evidence.fetch("candidates")).to eq([])
    decision = RecordingResolution::Decision.sole
    expect(decision.evidence.fetch("manual_identifier")).to include(
      "observed" => { "artist" => "Sample Artist", "recording" => "English title", "publication" => "English publication" },
      "artist_evidence" => "provider_verified", "recording_mbid" => recording_id, "edition_mbid" => release_id,
      "discovery_findings" => %w[alternate_artist_name different_script]
    )
    other = RecordingResolution::Surface.new(lastfm_account_id: account.id, artist: "Sample Artist", album: "English publication", track: "Another recording")
    hints = RecordingResolution::ManualIdentifier.hints(other, listener:, claims: {})
    expect(hints).to eq(artist_mbid: artist_id, edition_mbid: release_id)
    another = recording.merge("id" => SecureRandom.uuid, "title" => other.track)
    expect(client).to receive(:candidate_page).with(provider, artist: other.artist, title: other.track, catalog: true, artist_mbid: artist_id)
      .and_return("recordings" => [ another ], "count" => 1, "offset" => 0)
    next_evidence = RecordingResolution::Evaluator.new(provider, discogs: nil, workspace: true, discover: false,
      origins: false, catalog_identity: hints).call(other, {})
    expect(next_evidence.fetch("candidates").pluck("id")).to eq([ another.fetch("id") ])
    expect(RecordingResolution::Decision.count).to eq(1)
    expect(RecordingResolution::ManualIdentifier.hints(other, listener:, claims: { "artist_mbid" => SecureRandom.uuid })).to eq({})
    other.artist = "Sample Artists"
    expect(RecordingResolution::ManualIdentifier.hints(other, listener:, claims: {})).to eq({})
  end
end
