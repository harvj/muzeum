require "rails_helper"

RSpec.describe CanonicalCatalog::ExternalIdentity do
  let(:evidence) do
    { "source_url" => "https://catalog.example/artist/profile-1", "retrieved_at" => 1.minute.ago.iso8601,
      "assertions" => { "credited_name" => "small signal" } }
  end

  it "reuses an exact, case-sensitive external identity across catalog reviews and rejects a conflicting target" do
    artist, homonym = Array.new(2) { Artist.create!(name: "small signal", mbid: SecureRandom.uuid) }
    key = { provider: "fixture", external_id: "ArtistA" }
    association = described_class.associate!(entity: artist, evidence:, **key)
    expect(described_class.associate!(entity: artist, evidence:, **key)).to eq(association)
    expect(described_class.resolve(entity_kind: "artist", **key)).to eq(artist)
    expect(described_class.resolve(entity_kind: "artist", **key.merge(external_id: "artista"))).to be_nil
    expect { described_class.associate!(entity: homonym, evidence:, **key) }.to raise_error(described_class::Conflict)
    expect { association.update!(evidence: {}) }.to raise_error(ActiveRecord::ReadOnlyRecord)
  end

  it "binds a later MusicBrainz identifier without modifying the canonical entity or its memberships" do
    original_id = SecureRandom.uuid
    artist = Artist.create!(name: "small signal", mbid: original_id)
    another = Artist.create!(name: "small signal", mbid: SecureRandom.uuid)
    release = Release.create!(title: "One track")
    release.artists << artist
    before = artist.reload.attributes
    later = SecureRandom.uuid
    described_class.associate!(entity: artist, provider: "musicbrainz", external_id: later, evidence:)
    expect(described_class.resolve(provider: "musicbrainz", entity_kind: "artist", external_id: later)).to eq(artist)
    expect(described_class.resolve(provider: "musicbrainz", entity_kind: "artist", external_id: original_id)).to eq(artist)
    expect { described_class.associate!(entity: another, provider: "musicbrainz", external_id: original_id, evidence:) }
      .to raise_error(described_class::Conflict)
    request = CatalogImport.create!(kind: "artist", entity_id: artist.id, due_at: Time.current)
    store = CanonicalCatalog::Store.new(request, Struct.new(:provenance).new([]))
    expect do
      expect(store.artist("id" => later, "name" => "A source spelling")).to eq(artist)
    end.not_to change(Artist, :count)
    expect(artist.reload.attributes).to eq(before)
    expect(artist.releases).to contain_exactly(release)
  end

  it "reuses an associated recording during provider import and preserves source decisions" do
    recording = Recording.create!(title: "Original title", mbid: SecureRandom.uuid)
    later = SecureRandom.uuid
    described_class.associate!(entity: recording, provider: "musicbrainz", external_id: later, evidence:)
    expect do
      expect(CanonicalCatalog::Store.recording!("id" => later, "title" => "Source title")).to eq(recording)
    end.not_to change(Recording, :count)
    candidate = { "id" => later, "title" => "Source title" }
    expect(RecordingResolution::CatalogContext.new([ candidate ]).recording_for(later)).to eq(recording)
    expect(recording.reload.title).to eq("Original title")
    expect(RecordingSourceDecision.heads([ later ])).to be_empty
  end

  it "shares canonical identity without sharing listening decisions" do
    owner, listener = %w[owner listener].map { |name| User.create!(oidc_issuer: OidcClient::ISSUER, oidc_subject: "external-identity-#{name}") }
    archive = LastfmAccount.associate!(owner, "external-identity-archive")
    LastfmAccount.associate!(listener, archive.username)
    play = Scrobble.create!(user: archive.archive_user, lastfm_account: archive, played_at: Time.current,
      payload: { "track_name" => "Original", "artist_name" => "small signal", "album_name" => "One track" })
    recording = Recording.create!(title: "Original", mbid: SecureRandom.uuid)
    release = Release.create!(title: "One track", catalog_verified_at: Time.current)
    release.catalog_track_slots.create!(recording:, medium: 1, position: 1, title: recording.title, track_mbid: SecureRandom.uuid)
    ledger = RecordingResolution::Ledger
    ledger.record!(listener: owner, scrobble: play, scope: :surface, mode: "resolved", recording:, reason: "Reviewed")
    later = SecureRandom.uuid

    expect do
      described_class.associate!(entity: recording, provider: "musicbrainz", external_id: later, evidence:)
    end.not_to change(RecordingResolution::Decision, :count)
    expect(ledger.effective(owner).find(play.id).effective_recording_id).to eq(recording.id)
    expect(ledger.effective(listener).find(play.id).effective_recording_id).to be_nil

    selected = described_class.resolve(provider: "musicbrainz", entity_kind: "recording", external_id: later)
    ledger.record!(listener:, scrobble: play, scope: :surface, mode: "resolved", recording: selected, reason: "Independent choice")
    expect(ledger.effective(listener).find(play.id).effective_recording_id).to eq(recording.id)
    expect(release.catalog_track_slots.pluck(:recording_id)).to eq([ recording.id ])
  end

  it "rejects unsubstantiated writes before creating an association" do
    artist = Artist.create!(name: "small signal", mbid: SecureRandom.uuid)
    expect do
      described_class.associate!(entity: artist, provider: "fixture", external_id: "ArtistA", evidence: {})
    end.to raise_error(ArgumentError)
    expect(CatalogExternalIdentity.count).to eq(0)
  end
end
