require "rails_helper"

RSpec.describe RecordingResolution::Dashboard do
  around do |example|
    original = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    example.run
  ensure
    Rails.cache = original
  end

  def listener(name)
    User.create!(oidc_issuer: OidcClient::ISSUER, oidc_subject: name, lastfm_username: name)
  end

  def observation(owner, title, days_ago: 1, album: "Night Lines")
    owner.scrobbles.create!(played_at: days_ago.days.ago,
      payload: { artist_name: "Signals", album_name: album, track_name: title })
  end

  def resolve(owner, play, recording)
    RecordingResolution::Ledger.record!(listener: owner, scrobble: play, scope: :surface,
      mode: "resolved", reason: "Verified", recording:)
  end

  it "isolates listener caches, scopes effective counts, and reprioritizes related surfaces after resolution" do
    first = listener("dashboard-one")
    second = listener("dashboard-two")
    artist = Artist.create!(name: "Signals")
    recording = Recording.create!(title: "First track")
    recording.artists << artist
    release = Release.create!(title: "Night Lines", catalog_verified_at: Time.current)
    release.catalog_track_slots.create!(recording:, medium: 1, position: 1, title: recording.title)
    song = Song.create!(title: recording.title, artist_credit: artist.name)
    SongRecordingDecision.create!(recording:, song:, user: first, reason: "Verified")
    MusicalIdentityDecision.create!(entity: artist, user: first, colors: %w[brown salmon])
    MusicalIdentityDecision.create!(entity: artist, user: first, personal: true, colors: %w[blue yellow])

    play = observation(first, "First track")
    observation(first, "First track", days_ago: 2)
    remaining = observation(first, "Second track")
    observation(second, "Unshared surface", album: "Second private album")
    one = described_class.new(first)
    two = described_class.new(second)
    expect(one.refresh!.fetch("surfaces")).to eq("total" => 2, "resolved" => 0)
    expect(two.refresh!.fetch("surfaces")).to eq("total" => 1, "resolved" => 0)
    resolve(first, play, recording)
    one.retire_suggestion(play)
    retained = one.read
    expect(retained.fetch("surfaces")).to eq("total" => 2, "resolved" => 0)
    expect(retained.fetch("recommendations").pluck("observation_id")).to eq([ remaining.id ])
    expect(one.refreshing).to be(true)

    snapshot = one.refresh!
    expect(snapshot.fetch("surfaces")).to eq("total" => 2, "resolved" => 1)
    expect(snapshot.fetch("knowledge")).to eq("Artists" => 1, "Songs" => 1, "Recordings" => 1, "Releases" => 1)
    expect(snapshot.fetch("character")).to include("blue" => 1, "yellow" => 1, "brown" => 0, "neutral" => 0)
    expect(snapshot.fetch("recommendations").sole).to include("observation_id" => remaining.id,
      "reasons" => include("key" => "related_resolved", "count" => 1))
    expect(two.read.to_json).to include("Unshared surface")
    expect(two.read.to_json).not_to include("First track", "Second track", "Night Lines")
    first.user_lastfm_accounts.active.sole.revoke!
    expect(one.read).to be_nil
  end

  it "holds back an exhausted investigation until related evidence changes" do
    user = listener("dashboard-evidence")
    pending = observation(user, "Unclear track")
    surface = RecordingResolution::Ledger.attach!(pending)
    group = RecordingResolution::Group.create!(surface_id: surface.id, version: RecordingResolution::Ledger::VERSION, claims: {})
    request = CatalogImport.create!(kind: RecordingResolution::Investigation::KIND, entity_id: group.id, state: "failed", due_at: 1.hour.ago)
    request.update_columns(created_at: 1.hour.ago, updated_at: 1.hour.ago)

    dashboard = described_class.new(user)
    expect(dashboard.refresh!.fetch("recommendations")).to be_empty
    related = observation(user, "Recently identified")
    resolve(user, related, Recording.create!(title: "Recently identified"))
    expect(dashboard.refresh!.fetch("recommendations").sole.fetch("reasons")).to include("key" => "new_evidence")
    expect(CatalogImport.where(kind: RecordingResolution::Investigation::KIND).count).to eq(1)
  end
end
