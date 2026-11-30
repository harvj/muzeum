require "rails_helper"

RSpec.describe RecordingResolution::RetainedPublication do
  it "reuses complete programs on another surface and keeps only publication requests" do
    fixture = JSON.parse(Rails.root.join("spec/fixtures/recording_resolution/leisure_context.json").read).first
    album_editions = fixture.dig("evidence", "construction_editions")
    edition = album_editions.first
    group_mbid = edition.dig("release-group", "id")
    listener = User.create!(oidc_issuer: OidcClient::ISSUER, oidc_subject: "publication-context")
    account = LastfmAccount.associate!(listener, "publication-context")
    old = RecordingResolution::Surface.create!(lastfm_account_id: account.id, artist: "Blur", album: "Leisure", track: "High Cool")
    target = RecordingResolution::Surface.create!(lastfm_account_id: account.id, artist: "Blur", album: "Leisure", track: "Bang")
    group = RecordingResolution::Group.create!(surface_id: old.id, version: "test", claims: {})
    request = { "provider" => "musicbrainz", "endpoint" => "/ws/2/release/#{edition.fetch('id')}", "retrieved_at" => "2026-11-25T00:00:00Z" }
    incomplete = album_editions.second.deep_dup
    incomplete.fetch("media").first["track-count"] += 1
    RecordingResolution::Assessment.create!(group_id: group.id, version: "test", actor: "test", digest: "retained",
      evidence: { "construction_editions" => [ edition, incomplete ],
        "requests" => [ request, { "provider" => "musicbrainz", "endpoint" => "/ws/2/recording" } ],
        "candidates" => fixture.dig("evidence", "candidates") })

    expect(described_class.for(target, release_group_mbid: group_mbid)).to eq(
      "construction_editions" => [ edition ], "reused_publication_requests" => [ request ])
    expect(described_class.for(target, release_group_mbid: SecureRandom.uuid)).to be_empty
  end
end
