require "rails_helper"
require_relative "../support/oidc_flow"

RSpec.describe "Native listening", type: :request do
  include OidcFlow

  before { prepare_oidc }
  after { restore_oidc }

  it "lets a new listener log a release privately, correct it, reverse it, and retry safely" do
    finish_oidc
    listener = User.find_by!(oidc_subject: @subject)
    artist = Artist.create!(name: "Signal House")
    release = Release.create!(title: "Evening Program", catalog_verified_at: Time.current)
    release.release_artists.create!(artist:, position: 1)
    tracks = [ [ "First Light", 180_000 ], [ "Indigo", nil ], [ "After", 240_000 ] ]
    slots = tracks.map.with_index(1) do |(title, duration_ms), position|
      recording = Recording.create!(title:, duration_ms:)
      recording.recording_artists.create!(artist:, position: 1)
      release.catalog_track_slots.create!(recording:, title:, duration_ms:, position:, medium: 1)
    end
    outsider = User.create!(oidc_issuer: OidcClient::ISSUER, oidc_subject: "other-listener")
    expect(listener.source_account).to be_nil

    get release_path(release)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Evening Program", "Log listening")
    get new_listening_capture_path(release_id: release.id)
    expect(response.body).to include(*tracks.map(&:first))
    get new_listening_capture_path(q: "Evening")
    expect(response.body).to include("Evening Program")

    fields = { request_key: SecureRandom.uuid, release_id: release.id, slot_ids: slots.map(&:id),
      local_time: "2026-12-01T23:59", zone: "America/Chicago" }
    2.times do
      post listening_captures_path, params: { listening_capture: fields }, as: :json
      expect(response).to have_http_status(:no_content)
    end
    capture = listener.listening_captures.sole
    expect(capture.plays.order(:id).pluck(Arel.sql("payload->>'time_precision'"))).to eq(%w[approximate_minute estimated unknown_offset])
    expect(capture.plays.order(:id).pluck(:played_at)).to eq([ Time.utc(2026, 12, 2, 5, 59), Time.utc(2026, 12, 2, 6, 2), Time.utc(2026, 12, 2, 6, 2) ])
    expect(RecordingResolution::Ledger.effective(outsider).count(:id)).to eq(0)
    expect(CatalogListening.new(RecordingResolution::Ledger.for_recordings(listener, slots.map(&:recording_id))).total.plays).to eq(3)

    get archive_path
    expect(response.body).to include("First Light", "Indigo", "After")
    get "/archive/plays/#{capture.plays.first.id}"
    expect(response.body).to include("Correct listening", "Native listening")
    get edit_listening_capture_path(capture)
    expect(response).to have_http_status(:ok)

    update = fields.merge(request_key: SecureRandom.uuid, slot_ids: [ slots.last.id ], local_time: "2026-12-02T12:00")
    patch listening_capture_path(capture), params: { listening_capture: update }, as: :json
    expect(response).to have_http_status(:no_content)
    replacement = capture.reload.replacement
    expect(RecordingResolution::Ledger.effective(listener).pluck(:id)).to eq(replacement.plays.ids)
    post reverse_listening_capture_path(replacement), params: { request_key: SecureRandom.uuid }, as: :json
    expect(response).to have_http_status(:no_content)
    expect(RecordingResolution::Ledger.effective(listener)).to be_empty
    expect(capture.plays.count).to eq(3)

    2.times do
      post listening_captures_path, params: { listening_capture: fields.except(:release_id, :slot_ids)
        .merge(request_key: SecureRandom.uuid, recording_id: slots.first.recording_id) }, as: :json
      expect(response).to have_http_status(:no_content)
    end
    expect(RecordingResolution::Ledger.effective(listener).count(:id)).to eq(2)
    single_capture = listener.listening_captures.last
    get edit_listening_capture_path(single_capture, choose: "1", q: slots.last.title)
    expect(response.body).to include("Find a recording", slots.last.title)
    get edit_listening_capture_path(single_capture, recording_id: slots.last.recording_id)
    expect(response.body).to include("Save correction", slots.last.title)
  end

  it "includes imported and native Plays together while denying access to another account" do
    finish_oidc
    listener = User.find_by!(oidc_subject: @subject)
    outsider = User.create!(oidc_issuer: OidcClient::ISSUER, oidc_subject: "independent-native-listener")
    account = LastfmAccount.associate!(listener, "mixed-account")
    recording = Recording.create!(title: "Shared catalog recording", duration_ms: 180_000)
    imported = Scrobble.create!(user: listener, lastfm_account: account, played_at: Time.utc(2026, 12, 2, 10),
      payload: { artist_name: "Example", track_name: recording.title })
    RecordingResolution::Ledger.record!(listener:, scrobble: imported, scope: :surface, mode: "resolved",
      reason: "Disposable test", recording:)
    fields = { request_key: SecureRandom.uuid, recording_id: recording.id.to_s, local_time: "2026-12-02T10:00", zone: "UTC" }
    own = NativeListening::Capture.record!(listener:, fields:)
    other = NativeListening::Capture.record!(listener: outsider, fields:)
    expect(CatalogListening.new(RecordingResolution::Ledger.for_recordings(listener, recording.id)).total).to have_attributes(
      plays: 2, milliseconds: 360_000)
    expect(CatalogListening.new(RecordingResolution::Ledger.for_recordings(outsider, recording.id)).total.plays).to eq(1)
    get archive_path
    document = Nokogiri::HTML(response.body)
    expect(document.at_css("#archive-play-#{imported.id}")).to be_present
    expect(document.at_css("#archive-play-#{own.plays.sole.id}")).to be_present
    expect(document.at_css("#archive-play-#{other.plays.sole.id}")).to be_nil
    get edit_listening_capture_path(other)
    expect(response).to have_http_status(:not_found)
    get "/archive/plays/#{other.plays.sole.id}"
    expect(response).to have_http_status(:not_found)
    get "/archive/plays/#{own.plays.sole.id}"
    expect(response.body).to include("Imported plays to compare")
    expect(Recording.count).to eq(1)

    allow(ListeningCapture).to receive(:read_only?).and_return(true)
    post listening_captures_path, params: { listening_capture: fields.merge(request_key: SecureRandom.uuid) }, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(CatalogListening.new(RecordingResolution::Ledger.for_recordings(listener, recording.id)).total.plays).to eq(2)
  end

  it "isolates personal direct colors and restores the global palette when cleared" do
    finish_oidc
    listener = User.find_by!(oidc_subject: @subject)
    other = User.create!(oidc_issuer: OidcClient::ISSUER, oidc_subject: "color-curator")
    artist = Artist.create!(name: "Color Artist", mbid: SecureRandom.uuid)
    key = [ "Artist", artist.id ]
    global = other.id
    MusicalIdentityDecision.create!(user_id: global, entity: artist, colors: [ "green" ])
    patch musical_identity_artist_path(artist), params: { musical_identity: { scope: "personal", colors: [ "blue" ] } }
    expect(response).to have_http_status(:see_other)
    personal = MusicalIdentityDecision.personal_for([ artist ], listener).fetch(key)
    expect(MusicalIdentityDecision.presentation_for([ artist ], listener:).first.fetch(key).colors).to eq([ "blue" ])
    expect(MusicalIdentityDecision.presentation_for([ artist ], listener: other).first.fetch(key).colors).to eq([ "green" ])
    patch musical_identity_artist_path(artist), params: { musical_identity: { scope: "personal", head: personal.id, inherit: "1" } }
    expect(MusicalIdentityDecision.presentation_for([ artist ], listener:).first.fetch(key).colors).to eq([ "green" ])
  end
end
