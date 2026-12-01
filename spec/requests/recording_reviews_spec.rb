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
    source_slots = CatalogTrackSlot.order(:id).map(&:attributes)
    play = Scrobble.create!(user: listener, lastfm_account: listener.source_account, played_at: Time.current,
      payload: { "artist_name" => "Desire", "track_name" => "Dangerous Drug", "album_name" => "Games People Play" })
    surface = RecordingResolution::Ledger.attach!(play)
    claims = play.payload.slice(*RecordingResolution::PilotRunner::CLAIM_FIELDS)
    group = RecordingResolution::Group.create!(surface_id: surface.id, version: RecordingResolution::Ledger::VERSION, claims:)
    candidates = evidence.fetch("construction_editions").flat_map { |edition| edition.fetch("media") }
      .flat_map { |medium| medium.fetch("tracks") }.pluck("recording").select { |source| recordings.map(&:mbid).include?(source["id"]) }
      .uniq { |source| source["id"] }
    assessment = RecordingResolution::Assessment.create!(group_id: group.id,
      version: RecordingResolution::Assessment::INTERPRETATION_VERSION, digest: SecureRandom.hex(32), actor: "fixture",
      evidence: { "source_claims" => claims, "candidates" => candidates })
    get resolution_surface_path(play, assessment: assessment.id, candidate: other.mbid)
    expect(response).to have_http_status(:ok)
    page = Nokogiri::HTML(response.body)
    link = page.css("#review-candidates a").find { |item| item.text == "Merge recordings" }
    expect(link).to be_present
    expect(page.css("#review-candidates .resolution-option, #review-candidates a").to_a.index(link))
      .to be > page.css("#review-candidates .resolution-option, #review-candidates a").to_a.rindex { |node| node.matches?(".resolution-option") }
    expect(page.css("#review-candidates .resolution-option").size).to eq(2)
    get link["href"]
    expect(response).to have_http_status(:ok)
    form = Nokogiri::HTML(response.body)
    token = form.at_css('input[name="expected"]')["value"]
    expect(form.at_css('input[name="survivor_id"][checked]')["value"]).to eq(first.id.to_s)
    post recording_identity_path(first), params: { with: [ other.id ], survivor_id: first.id, duration_source_id: other.id,
      expected: token, resolution_return: form.at_css('input[name="resolution_return"]')["value"],
      reason: "Owner listening comparison confirms the same mix" }
    expect(response).to redirect_to(resolution_surface_path(play, assessment: assessment.id, candidate: other.mbid, anchor: "review-candidates"))
    follow_redirect!
    page = Nokogiri::HTML(response.body)
    expect(page.css("#review-candidates .resolution-option").size).to eq(1)
    expect(page.css("a").map(&:text)).to include("Dangerous Drug", "Games People Play")
    expect(response.body).not_to include("Merge recordings")
    expect(CatalogTrackSlot.order(:id).map(&:attributes)).to eq(source_slots)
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
