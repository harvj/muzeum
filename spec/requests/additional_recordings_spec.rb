require "rails_helper"
require_relative "../support/oidc_flow"
require_relative "../support/additional_recording_fixture"

RSpec.describe "Additional recording membership", type: :request do
  include OidcFlow
  include AdditionalRecordingFixture
  before { prepare_oidc }
  after { restore_oidc }

  it "admits the reviewed source, counts it by listener, and explicitly reclassifies under a verified original" do
    finish_oidc
    user = User.find_by!(oidc_subject: @subject)
    LastfmAccount.associate!(user, "provisional-membership")
    release, original, mbid, vinyl = seed_additional_recording_release
    base = ReleaseConfiguration.retain!(release, original, provenance: {})
    ReleaseConfigurationDecision.select!(user, release, base)
    get release_path(release)
    expect(response.body).not_to include("Greenbrier")
    expect(Nokogiri::HTML(response.body).css(".additional-track-table")).to be_empty
    expanded = ReleaseConfiguration.retain!(release, vinyl, provenance: {})
    ReleaseConfigurationDecision.select!(user, release, expanded)
    get release_path(release, edition_evidence: mbid)
    expect(response.body).not_to include("Greenbrier")
    get release_edition_evidence_path(release)
    expect(response.body).to include("Greenbrier", "Admit additional recording")
    ReleaseConfigurationDecision.select!(user, release, base)

    revision = RecordingResolution::ReleaseTracklist.new(release).revision
    choice = { source_recording_mbid: mbid, edition_mbid: vinyl.fetch("id"), release_revision_id: revision.id }
    expect do
      post admit_edition_track_release_path(release), params: choice
    end.to change(Recording, :count).by(1).and change(CatalogTrackSlot.additional_appearances, :count).by(1)
    expect do
      post admit_edition_track_release_path(release), params: choice
    end.not_to change(CatalogTrackSlot, :count)
    recording = Recording.find_by!(mbid:)
    expect(ReleaseTrackListeningDecision.count).to eq(0)
    payload = { artist_name: "Songs: Ohia", track_name: recording.title, album_name: release.title }
    play = Scrobble.create!(user:, lastfm_account: user.source_account, payload:, played_at: 3.days.ago)
    RecordingResolution::Ledger.record!(listener: user, scrobble: play, scope: :surface, mode: "resolved", reason: "Fixture", recording:)
    observed = play.reload.attributes
    counts = -> { ReleaseConfigurationSelection.new(user, [ release.id ]).memberships.count { |pair| pair.last == recording.id } }
    expect(counts.call).to eq(0)

    %w[include exclude include].zip([ 1, 0, 1 ]).each do |decision, expected|
      patch track_listening_release_path(release), params: { decision:, recording_id: recording.id }
      expect(response).to have_http_status(:see_other)
      expect(counts.call).to eq(expected)
      get release_path(release)
      expect(response.body).to include("Greenbrier", "#{expected} distinct resolved observation")
    end
    other = User.create!(oidc_issuer: OidcClient::ISSUER, oidc_subject: "other-provisional-listener")
    expect(ReleaseConfigurationSelection.new(other, [ release.id ]).memberships.map(&:last)).not_to include(recording.id)
    ReleaseConfigurationDecision.select!(user, release, expanded)
    expect(counts.call).to eq(1)
    get release_path(release)
    expect(Nokogiri::HTML(response.body).css(".additional-track-table")).to be_empty
    ReleaseConfigurationDecision.select!(user, release, base)

    target_edition = vinyl.deep_dup
    target_edition.merge!("id" => SecureRandom.uuid, "title" => "Disposable original single",
      "release-group" => { "id" => SecureRandom.uuid, "title" => "Disposable original single",
        "primary-type" => "Single", "first-release-date" => "2004" })
    medium = target_edition.fetch("media").sole
    track = medium.fetch("tracks").find { |item| item.dig("recording", "id") == mbid }
    medium.merge!("track-count" => 1, "tracks" => [ track.merge("id" => SecureRandom.uuid, "position" => 1, "number" => "1") ])
    request = CatalogImport.create!(kind: "release_construction", state: "imported", entity_id: 0, due_at: Time.current)
    destination = Release.transaction do
      CanonicalCatalog::Store.new(request, Struct.new(:provenance).new([])).release(target_edition,
        CanonicalCatalog::Edition.new(target_edition, target_edition.fetch("id")).slots, strict_collection: true)
    end
    expect(counts.call).to eq(1)
    expect do
      post reclassify_edition_track_release_path(release), params: { recording_id: recording.id, original_release_id: destination.id }
    end.not_to change { [ Recording.count, Release.count, RecordingSourceDecision.count, RecordingResolution::Decision.count, Scrobble.count ] }
    expect(response).to have_http_status(:see_other)
    expect(counts.call).to eq(0)
    expect(recording.admitted_releases).to contain_exactly(destination)
    expect(CatalogImport.find_by!(kind: "release_track_reclassification").context.fetch("removed_memberships").sole)
      .to include("source_recording_mbid" => mbid)
    expect(play.reload.attributes).to eq(observed)
    expect(ReleaseTrackListeningDecision.order(:id).pluck(:included)).to eq([ true, false, true ])
    get release_path(destination)
    expect(response.body).to include("1 distinct resolved observation")
    get recording_path(recording)
    expect(response.body).to include("1 resolved listening observation")
    ReleaseConfigurationDecision.select!(user, release, expanded)
    get release_path(release)
    expect(response.body).to include("0 distinct resolved observations")
    expect(response.body).not_to include("Greenbrier")
    get release_edition_evidence_path(release)
    expect(response.body).to include("Greenbrier")
  end
end
