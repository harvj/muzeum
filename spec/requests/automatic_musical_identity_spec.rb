require "rails_helper"
require_relative "../support/oidc_flow"

RSpec.describe "Automatic musical identity", type: :request do
  include OidcFlow

  before { prepare_oidc }
  after { restore_oidc }

  def automatic_colors_for(artist)
    request = CatalogImport.create!(kind: MusicalIdentity::AutomaticAssignment::KIND, entity_id: artist.id, state: "imported", due_at: Time.current)
    source = { "id" => artist.mbid, "genres" => [ { "name" => "jazz-funk", "count" => 4 } ] }
    MusicalIdentity::AutomaticAssignment.record!(artist, request, source, provenance: {})
  end

  it "displays shared colors and protects ordinary curator edits and deliberate neutrality from recalculation" do
    finish_oidc
    listener = User.find_by!(oidc_subject: @subject)
    artist = Artist.create!(name: "Jazz group", mbid: SecureRandom.uuid)
    revision = automatic_colors_for(artist)

    get musical_identity_artist_path(artist)
    expect(response.body).to include("Assigned using MusicBrainz evidence")
    expect(response.body).not_to include("Confirm provisional colors", "Reject provisional colors")
    patch musical_identity_artist_path(artist), params: { musical_identity: { global: "save", colors: [ "pink" ] } }
    expect(response).to have_http_status(:forbidden)

    account = LastfmAccount.associate!(listener, "automatic-color-curator")
    ListeningProfile.establish!(account:, owner: listener, reference: "Fixture authorization")
    patch musical_identity_artist_path(artist), params: { musical_identity: { global: "save", colors: [ "pink" ] } }
    shared = MusicalIdentityDecision.sole
    expect(shared).to have_attributes(colors: [ "pink" ], personal: false, user: listener)
    expect(automatic_colors_for(artist)).to be_nil
    expect(revision.reload.evidence.dig("musicbrainz", "genres").pluck("name")).to eq([ "jazz-funk" ])

    patch musical_identity_artist_path(artist), params: { musical_identity: { global: "clear", global_head: shared.id } }
    expect(MusicalIdentityDecision.order(:id).last.colors).to be_empty
    expect(automatic_colors_for(artist)).to be_nil
    get artist_path(artist)
    expect(response.body).to include("Neutral")
    expect(response.body).not_to include('data-identity-first="light-green"')
  end

  it "preserves shared and personal editing after the reset and rejects a stale shared form" do
    finish_oidc
    listener = User.find_by!(oidc_subject: @subject)
    account = LastfmAccount.associate!(listener, "reset-color-curator")
    ListeningProfile.establish!(account:, owner: listener, reference: "Fixture authorization")
    artist = Artist.create!(name: "Reset ensemble", mbid: SecureRandom.uuid)
    automatic_colors_for(artist)
    original = MusicalIdentityDecision.create!(entity: artist, user: listener, colors: [ "brown" ])
    MusicalIdentity::ArtistReset.apply!(artist.id)
    get shared_musical_identity_artist_path(artist)
    head = Nokogiri::HTML(response.body).at_css("input[name='musical_identity[global_head]']")["value"]

    expect(head).to include("reset-")
    patch musical_identity_artist_path(artist), params: { musical_identity: { global: "save", global_head: original.id, colors: [ "blue" ] } }
    expect(MusicalIdentityDecision.count).to eq(1)
    patch musical_identity_artist_path(artist), params: { musical_identity: { global: "save", global_head: head, colors: [ "blue" ] } }
    patch musical_identity_artist_path(artist), params: { musical_identity: { scope: "personal", colors: [ "pink" ] } }

    expect(MusicalIdentityDecision.where(personal: false).order(:id).pluck(:colors)).to eq([ [ "brown" ], [ "blue" ] ])
    expect(MusicalIdentityDecision.where(personal: true).sole.colors).to eq([ "pink" ])
    expect(automatic_colors_for(artist)).to be_nil
  end

  it "retains a historical three-color decision and discloses the two-color display to its owner" do
    finish_oidc
    listener = User.find_by!(oidc_subject: @subject)
    artist = Artist.create!(name: "Earlier palette", mbid: SecureRandom.uuid)
    decision = MusicalIdentityDecision.new(entity: artist, user: listener, personal: true,
      colors: %w[pink gray blue], rationale: "Originally three colors")
    decision.save!(validate: false)

    get musical_identity_artist_path(artist)
    expect(response.body).to include("The first two are effective", "Originally three colors", "Soulful · Warm · Grooving")
    expect(response.body).not_to include("data-identity-third")
    expect(decision.reload.colors).to eq(%w[pink gray blue])
  end

  it "uses the listener’s effective palette on listening charts without changing private play accounting" do
    finish_oidc
    listener = User.find_by!(oidc_subject: @subject)
    artist = Artist.create!(name: "Played ensemble", mbid: SecureRandom.uuid)
    automatic_colors_for(artist)
    recording = Recording.create!(title: "Program", duration_ms: 180_000)
    recording.recording_artists.create!(artist:, position: 1)
    post listening_captures_path, params: { listening_capture: {
      request_key: SecureRandom.uuid, recording_id: recording.id, local_time: Time.current.strftime("%Y-%m-%dT%H:%M"), zone: "UTC"
    } }, as: :json
    expect(response).to have_http_status(:no_content)

    get artist_path(artist)
    expect(Nokogiri::HTML(response.body).at_css(".identity-chart")["data-identity-first"]).to eq("light-green")
    patch musical_identity_artist_path(artist), params: { musical_identity: { scope: "personal", colors: [ "pink" ] } }
    get artist_path(artist)
    expect(Nokogiri::HTML(response.body).at_css(".identity-chart")["data-identity-first"]).to eq("pink")
    expect(CatalogListening.new(RecordingResolution::Ledger.for_recordings(listener, [ recording.id ])).total.plays).to eq(1)
  end
end
