require "rails_helper"
require_relative "../support/oidc_flow"

RSpec.describe "Multilingual canonical presentation", type: :request do
  include OidcFlow

  before { prepare_oidc }
  after { restore_oidc }

  it "displays and searches the published bilingual Sakamoto program without changing identities or listening" do
    finish_oidc
    listener = User.find_by!(oidc_subject: @subject)
    account = LastfmAccount.associate!(listener, "multilingual-catalog")
    artist = Artist.create!(name: "坂本慎太郎", mbid: SecureRandom.uuid)
    release = Release.create!(title: "まともがわからない", primary_type: "single", release_year: 2013, release_month: 1, release_day: 11,
      catalog_verified_at: Time.current, ingested_from_release_mbid: SecureRandom.uuid)
    ReleaseArtist.create!(release:, artist:, position: 1)
    titles = { "まともがわからない" => "Don't Know What's Normal", "死者より" => "From the Dead", "悲しみのない世界" => "World Without Sadness" }
    recordings = titles.keys.each_with_index.map do |title, index|
      recording = Recording.create!(title:, mbid: SecureRandom.uuid, duration_ms: [ 269_000, 281_000, 185_000 ].fetch(index))
      RecordingArtist.create!(recording:, artist:, position: 1)
      release.catalog_track_slots.create!(recording:, title:, medium: 1, position: index + 1, track_mbid: SecureRandom.uuid)
      recording
    end
    album_recording = recordings.first
    song = Song.create!(title: album_recording.title, artist_credit: artist.name)
    SongRecordingDecision.record!(listener:, recording: album_recording, song:, expected_head: nil, reason: "Fixture")
    play = Scrobble.create!(user: listener, lastfm_account: account, played_at: Time.current,
      payload: { artist_name: artist.name, album_name: release.title, track_name: album_recording.title })
    decision = RecordingResolution::Ledger.record!(listener:, scrobble: play, scope: :surface, mode: "resolved",
      reason: "Fixture", recording: album_recording)

    source = "https://zelonerecords.com/wordpress/?lang=ja&p=938"
    [ [ artist, "Shintaro Sakamoto" ], [ release, titles.fetch(release.title) ], [ song, titles.fetch(song.title) ],
      *recordings.map { |recording| [ recording, titles.fetch(recording.title) ] } ].each do |entity, english|
      original = entity.attributes
      patch canonical_names_path(kind: entity.model_name.singular, id: entity.id),
        params: { canonical_name: { name: english, locale: "en", kind: "published_translation", source_url: source, prefer: "1" } }
      expect(response).to have_http_status(:see_other)
      expect(entity.reload.attributes).to eq(original)
    end

    get release_path(release)
    document = Nokogiri::HTML(response.body)
    expect(document.at_css("h1").text).to include("Don't Know What's Normal")
    expect(document.at_css(".catalog-heading-copy > .canonical-original-name").text).to eq(release.title)
    expect(document.css("table .canonical-original-name")).to be_empty
    expect(document.css("table").map(&:text).join).to include(*titles.values)
    expect(document.css("table").map(&:text).join).to include("4:29", "4:41", "3:05")

    get artist_path(artist)
    expect(Nokogiri::HTML(response.body).at_css("h1").text).to include("Shintaro Sakamoto")
    get song_path(song)
    expect(Nokogiri::HTML(response.body).at_css("h1").text).to include("Don't Know What's Normal")
    get recordings_path(q: "悲しみのない世界")
    expect(response.body).to include("World Without Sadness")
    expect(Nokogiri::HTML(response.body).css(".canonical-original-name")).to be_empty
    get archive_path(q: "Shintaro Sakamoto")
    document = Nokogiri::HTML(response.body)
    expect(document.at_css("#archive-play-#{play.id}").text).to include("Shintaro Sakamoto", "Don't Know What's Normal")
    expect(document.css(".canonical-original-name")).to be_empty
    expect(RecordingResolution::Decision.sole).to eq(decision)
    discovery = RecordingResolution::Surface.new(artist: "Shintaro Sakamoto", album: "Don't Know What's Normal", track: "From the Dead")
    expect(RecordingResolution::LocalCandidates.catalog_identity(discovery)).to include(
      artist_mbid: artist.mbid, edition_mbid: release.ingested_from_release_mbid, recording_mbid: recordings.second.mbid,
      recording_alias: "From the Dead")

    patch canonical_names_path(kind: "artist", id: artist.id), params: { canonical_name: { preferred_name: artist.name } }
    get artist_path(artist)
    document = Nokogiri::HTML(response.body)
    expect(document.at_css("h1").text).to include(artist.name)
    expect(document.at_css(".catalog-heading-copy > .canonical-original-name")).to be_nil
  end

  it "keeps provider locale evidence and requires a managed archive to add names" do
    finish_oidc
    artist = Artist.create!(name: "原名", mbid: SecureRandom.uuid)
    source = "https://musicbrainz.org/artist/#{artist.mbid}"
    CanonicalCatalog::Names.retain_provider_aliases!(artist, [
      { "name" => "Provider display name", "locale" => "en", "type" => "Artist name", "primary" => true },
      { "name" => "Unverified search hint", "locale" => "en", "type" => "Search hint" }
    ], source_url: source)
    get artist_path(artist)
    expect(response.body).to include("Provider display name", "原名")
    expect(response.body).not_to include("Unverified search hint")
    expect do
      patch canonical_names_path(kind: "artist", id: artist.id),
        params: { canonical_name: { name: "Unauthorized name", locale: "en", kind: "alternate", source_url: source } }
    end.not_to change(CatalogRevision, :count)
    expect(response).to have_http_status(:forbidden)
  end
end
