require "rails_helper"
require_relative "../support/oidc_flow"

RSpec.describe "Provisional musical identity", type: :request do
  include OidcFlow

  before { prepare_oidc }
  after { restore_oidc }

  def proposal_for(artist)
    request = CatalogImport.create!(kind: MusicalIdentity::Provisional::KIND, entity_id: artist.id, state: "imported", due_at: Time.current)
    source = { "id" => artist.mbid, "genres" => [ { "name" => "jazz-funk", "count" => 4 } ] }
    MusicalIdentity::Provisional.record!(artist, request, source, provenance: {})
  end

  it "lets only curators confirm or reject a specific proposal and retains its evidence" do
    finish_oidc
    listener = User.find_by!(oidc_subject: @subject)
    first = Artist.create!(name: "Jazz group", mbid: SecureRandom.uuid)
    second = Artist.create!(name: "Other jazz group", mbid: SecureRandom.uuid)
    proposal = proposal_for(first)
    rejected = proposal_for(second)
    confirm = { global: "confirm", provisional_head: proposal.id }

    get artist_path(first)
    expect(response.body).to include("Provisional shared assignment", "jazz-funk")
    expect(response.body).not_to include("Confirm provisional colors")
    patch musical_identity_artist_path(first), params: { musical_identity: confirm }
    expect(response).to have_http_status(:forbidden)

    account = LastfmAccount.associate!(listener, "provisional-color-curator")
    ListeningProfile.establish!(account:, owner: listener, reference: "Fixture authorization")
    get artist_path(first)
    expect(response.body).to include("Confirm provisional colors")
    patch musical_identity_artist_path(first), params: { musical_identity: confirm.merge(provisional_head: rejected.id) }
    expect(MusicalIdentityDecision.count).to eq(0)
    patch musical_identity_artist_path(first), params: { musical_identity: confirm }
    decision = MusicalIdentityDecision.sole
    expect(decision).to have_attributes(colors: %w[light-green blue], personal: false, user: listener)
    review = CatalogRevision.find_by!(entity_type: MusicalIdentity::Provisional::REVIEW_TYPE, entity_id: first.id)
    expect(review.evidence).to include("decision_id" => decision.id, "provisional_revision_id" => proposal.id)
    expect(proposal.reload.evidence.dig("musicbrainz", "genres").pluck("name")).to eq([ "jazz-funk" ])

    patch musical_identity_artist_path(second), params: { musical_identity: { global: "reject", provisional_head: rejected.id } }
    expect(MusicalIdentity::Provisional.assignments([ second ])).to be_empty
    proposal_for(second)
    expect(MusicalIdentity::Provisional.assignments([ second ])).to be_empty
  end

  it "uses the listener’s effective palette on listening charts without changing private play accounting" do
    finish_oidc
    listener = User.find_by!(oidc_subject: @subject)
    artist = Artist.create!(name: "Played ensemble", mbid: SecureRandom.uuid)
    proposal_for(artist)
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
