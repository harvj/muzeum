require "rails_helper"
require_relative "../support/oidc_flow"

RSpec.describe "Recording identity and description review", type: :request do
  include OidcFlow
  before { prepare_oidc }
  after { restore_oidc }

  it "reviews, reconciles, and reverses the two verified Dangerous Drug appearances" do
    finish_oidc
    listener = User.find_by!(oidc_subject: @subject)
    LastfmAccount.associate!(listener, "dangerous-drug-review")
    evidence = JSON.parse(Rails.root.join("spec/fixtures/recording_resolution/vampire_publications.json").read)
    recordings = %w[Dangerous\ Drug Games\ People\ Play].map do |title|
      edition = evidence.fetch("construction_editions").find { |source| source["title"] == title }
      track = edition.fetch("media").first.fetch("tracks").find { |slot| slot["title"] == "Dangerous Drug" }
      recording = Recording.create!(title: track.fetch("title"), mbid: track.dig("recording", "id"), duration_ms: track.fetch("length"))
      release = Release.create!(title:, catalog_verified_at: Time.current)
      release.catalog_track_slots.create!(recording:, title: recording.title, track_mbid: track.fetch("id"), position: track.fetch("position"),
        duration_ms: track.fetch("length"), source_recording_mbid: recording.mbid, medium: 1)
      recording
    end
    first, other = recordings
    get recording_identity_path(first, with: [ other.id ])
    expect(response).to have_http_status(:ok)
    form = Nokogiri::HTML(response.body)
    token = form.at_css('input[name="expected"]')["value"]
    expect(form.at_css('input[name="survivor_id"][checked]')["value"]).to eq(first.id.to_s)
    post recording_identity_path(first), params: { with: [ other.id ], survivor_id: first.id, duration_source_id: other.id,
      expected: token, reason: "Owner listening comparison confirms the same mix" }
    expect(response).to redirect_to(recording_path(first))
    get recording_path(other)
    expect(response.body).to include("Effective recording")
    get recording_identity_path(first)
    expect(response.body).to include("Reverse the latest reconciliation")
    token = Nokogiri::HTML(response.body).at_css('input[name="expected"]')["value"]
    post reverse_recording_identity_path(first), params: { expected: token, reason: "Retest distinct identities" }
    expect(response).to redirect_to(recording_path(first))
    expect(RecordingSourceDecision.resolve(other.mbid)).to eq(other)

    get recording_description_path(other)
    expect(response).to have_http_status(:ok)
    patch recording_description_path(other), params: { description: "Alternate studio version" }
    expect(response).to redirect_to(recording_path(other))
    get recording_path(other)
    expect(response.body).to include("Alternate studio version")
  end
  it "keeps the three documented studio-mix pairs distinct and describes each version" do
    finish_oidc
    listener = User.find_by!(oidc_subject: @subject)
    LastfmAccount.associate!(listener, "desire-mixes-review")
    evidence = JSON.parse(Rails.root.join("spec/fixtures/recording_resolution/vampire_publications.json").read)
    titles = [ "Vampire", "Human Nature", "Darkside" ]
    editions = %w[Dangerous\ Drug Games\ People\ Play].map do |name|
      evidence.fetch("construction_editions").find { |entry| entry["title"] == name }
    end
    titles.each do |title|
      song = Song.create!(title:, artist_credit: "Desire")
      recordings = editions.zip([ "Single mix", "Album mix" ]).map do |edition, description|
        slot = edition.fetch("media").first.fetch("tracks").find { |track| track["title"] == title }
        recording = Recording.create!(title:, mbid: slot.dig("recording", "id"), duration_ms: slot["length"])
        SongRecordingDecision.record!(listener:, recording:, song:, expected_head: nil, reason: "Owner comparison of distinct mixes")
        patch recording_description_path(recording), params: { description: }
        expect(response).to redirect_to(recording_path(recording))
        recording
      end
      get song_path(song)
      expect(response.body).to include("Single mix", "Album mix")
      expect(song.recordings.ids).to match_array(recordings.map(&:id))
      expect(recordings.map { |recording| recording.effective_recording.id }).to eq(recordings.map(&:id))
    end
    expect(RecordingReconciliation.count).to eq(0)
  end

end
