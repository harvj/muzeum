require "rails_helper"
require_relative "../support/oidc_flow"

RSpec.describe "Independent publication review", type: :request do
  include OidcFlow
  before { prepare_oidc }
  after { restore_oidc }

  it "retains editable surface suggestions when a Spotify caption has no matching Apple publication" do
    finish_oidc
    listener = User.find_by!(oidc_subject: @subject)
    account = LastfmAccount.associate!(listener, "publication-preparation-fixture")
    play = Scrobble.create!(user: listener, lastfm_account: account, played_at: Time.current,
      payload: { "artist_name" => "Small Signal", "album_name" => "Signal", "track_name" => "First Signal" })
    source = "https://open.spotify.com/album/#{'a' * 22}"
    stub_request(:get, "https://open.spotify.com/oembed").with(query: { url: source, format: "json" })
      .to_return(body: { title: "Signal" }.to_json)
    allow(PublicationEvidence::Search).to receive(:call).with(artist: "Small Signal", album: "Signal")
      .and_return("state" => "checked", "results" => [], "checked_count" => 8)
    expect(PublicationEvidence::AppleLookup).not_to receive(:call)

    path = preview_independent_publication_resolution_surface_path(play)
    post path, params: { retrieve: "1", publication: { source_url: source } }
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("None of the Apple Music results matched", "8 Apple Music results checked")
    document = Nokogiri::HTML(response.body)
    expect(document.css('input[name="publication[source_url]"]').map { |input| input["value"] }).to eq([ source ])
    expect(document.at_css('input[name="publication[artists][0][name]"]')["value"]).to eq("Small Signal")
    expect(document.at_css('input[name="publication[program][0][title]"]')["value"]).to eq("First Signal")

    fields = {
      source_url: source, title: "Signal", type: "single", date: "2025",
      artists: { "0" => { name: "small signal" } },
      program: { "0" => { title: "First Signal", duration: "2:12" } }
    }
    expect do
      post path, params: { publication: fields }
    end.not_to change(RecordingResolution::Decision, :count)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Resolution preview", "Create artist small signal")
  end

  it "requires a choice for an artist name match, then admits the publication with that Artist and no artist URL" do
    finish_oidc
    listener = User.find_by!(oidc_subject: @subject)
    account = LastfmAccount.associate!(listener, "publication-existing-artist")
    artist = Artist.create!(name: "Existing Artist", mbid: SecureRandom.uuid)
    other = Artist.create!(name: "Other Artist", mbid: SecureRandom.uuid)
    color = MusicalIdentityDecision.create!(entity: artist, user: listener, colors: %w[blue])
    play = Scrobble.create!(user: listener, lastfm_account: account, played_at: Time.current,
      payload: { artist_name: artist.name, album_name: "New Single", track_name: "New Single" })

    get independent_publication_resolution_surface_path(play)
    expect(response.body).to include("Existing Muzeum Artist", "Choose if this is the same artist",
      "https://musicbrainz.org/artist/#{artist.mbid}")

    preview = preview_independent_publication_resolution_surface_path(play)
    fields = { title: "New Single", source_url: "https://example.org/new-single", date: "2025", type: "single",
      program: { "0" => { title: "New Single", duration: "3:15" } } }
    post preview, params: { publication: fields.merge(artists: { "0" => { name: artist.name } }) }
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("Choose the existing Muzeum Artist")

    post preview, params: { publication: fields.merge(artists: { "0" => {
      name: artist.name, artist_id: artist.id, url: "https://musicbrainz.org/artist/#{other.mbid}"
    } }) }
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("artist identity URL conflicts")

    selected = fields.merge(artists: { "0" => { name: artist.name, artist_id: artist.id } })
    post preview, params: { publication: selected }
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Reuse artist", "Create recording New Single")
    expect(RecordingResolution::Decision.count).to eq(0)
    token = Nokogiri::HTML(response.body).at_css('input[name="publication_token"]')["value"]
    expect do
      post confirm_independent_publication_resolution_surface_path(play), params: { publication_token: token, source_checked: "1" }
    end.not_to change(Artist, :count)
    expect(flash[:notice]).to eq("Publication and recording decision saved.")
    expect(Release.find_by!(title: "New Single").artists).to contain_exactly(artist)
    expect(Recording.find_by!(title: "New Single").artists).to contain_exactly(artist)
    expect(MusicalIdentityDecision.latest_for([ artist ]).fetch([ "Artist", artist.id ])).to eq(color)
  end

  it "recognizes checked identities and requires explicit reuse for unassociated title matches" do
    finish_oidc
    listener = User.find_by!(oidc_subject: @subject)
    account = LastfmAccount.associate!(listener, "publication-recognized-catalog")
    artist = Artist.create!(name: "Recognized Artist", mbid: SecureRandom.uuid)
    recording = Recording.create!(title: "Recognized Track", duration_ms: 120_000, mbid: SecureRandom.uuid)
    RecordingArtist.create!(recording:, artist:, position: 1)
    release = Release.create!(title: "Recognized Single", primary_type: "single", catalog_verified_at: Time.current)
    ReleaseArtist.create!(release:, artist:, position: 1)
    release.catalog_track_slots.create!(recording:, title: recording.title, duration_ms: recording.duration_ms, medium: 1, position: 1)
    song = Song.create!(title: recording.title, artist_credit: artist.name)
    play = Scrobble.create!(user: listener, lastfm_account: account, played_at: Time.current,
      payload: { artist_name: artist.name, album_name: release.title, track_name: recording.title })

    get independent_publication_resolution_surface_path(play)
    expect(response.body).to include("Existing Muzeum Release", "Existing Muzeum Recording", "Existing Muzeum Song")

    fields = { title: release.title, source_url: "https://example.org/recognized-single", date: "2025", type: "single",
      artists: { "0" => { name: artist.name, url: "https://musicbrainz.org/artist/#{artist.mbid}" } },
      program: { "0" => { title: recording.title, duration: "2:00", url: "https://musicbrainz.org/recording/#{recording.mbid}" } } }
    preview = preview_independent_publication_resolution_surface_path(play)
    post preview, params: { publication: fields }
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("possible existing release")
    fields[:release_id] = release.id
    post preview, params: { publication: fields }
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("Choose the existing Muzeum Song")
    fields[:program]["0"][:song_id] = song.id
    post preview, params: { publication: fields }
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Reuse artist", "Reuse release", "Reuse recording", "Reuse Song #{song.title}")
    expect(response.body).not_to include("Create recording", "Create Song")
    token = Nokogiri::HTML(response.body).at_css('input[name="publication_token"]')["value"]
    counts = -> { [ Artist.count, Song.count, Recording.count, Release.count, CatalogTrackSlot.count ] }
    expect do
      post confirm_independent_publication_resolution_surface_path(play), params: { publication_token: token, source_checked: "1" }
    end.not_to change(&counts)
    expect(SongRecordingDecision.heads.find_by!(recording:).song).to eq(song)
    expect(RecordingResolution::Ledger.effective(listener).find(play.id).effective_recording_id).to eq(recording.id)

    fields[:program]["0"].delete(:song_id)
    post preview, params: { publication: fields }
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Reuse Song #{song.title}")
  end

  it "admits a checked single during incomplete MusicBrainz coverage and reuses the artist on a standalone collaboration" do
    finish_oidc
    listener = User.find_by!(oidc_subject: @subject)
    account = LastfmAccount.associate!(listener, "independent-publication-fixture")
    unrelated = Artist.create!(name: "Unrelated performer", mbid: SecureRandom.uuid)
    homonym = Recording.create!(title: "First signal", mbid: SecureRandom.uuid)
    RecordingArtist.create!(recording: homonym, artist: unrelated, position: 1)
    artist_url = "https://open.spotify.com/artist/aaaaaaaaaaaaaaaaaaaaaa"
    solo = Scrobble.create!(user: listener, lastfm_account: account, played_at: 2.minutes.ago,
      payload: { "track_name" => "First signal", "artist_name" => "small signal", "album_name" => "First signal" })
    collaboration = Scrobble.create!(user: listener, lastfm_account: account, played_at: 1.minute.ago,
      payload: { "track_name" => "Second signal", "artist_name" => "small signal & relay", "album_name" => "Second signal" })
    surface = RecordingResolution::Ledger.attach!(solo)
    group = RecordingResolution::Group.create!(surface_id: surface.id, claims: {}, version: RecordingResolution::Ledger::VERSION)
    RecordingResolution::Assessment.create!(group_id: group.id, version: RecordingResolution::Assessment::INTERPRETATION_VERSION,
      actor: "fixture", digest: SecureRandom.hex(32), evidence: { "partial" => true, "recording_search_failures" => [ { "http_status" => 503 } ] })
    [ solo, collaboration ].each_with_index do |play, index|
      title = play.payload.fetch("track_name")
      suffix = %w[b c].fetch(index)
      track_url = "https://open.spotify.com/track/#{suffix * 22}"
      source_url = index.zero? ? "https://open.spotify.com/album/#{suffix * 22}" : track_url
      fields = {
        source_url:, title:, date: "2025-09-17", type: index.zero? ? "single" : "standalone", track_count: "1",
        credits: "small signal | #{artist_url}" + (index.zero? ? "" : "\nrelay | https://example.org/artists/relay"),
        tracks: "#{title} | 2:12 | #{track_url}"
      }
      counts = -> { [ Artist.count, Recording.count, Release.count, RecordingResolution::Decision.count ] }
      expect do
        post preview_independent_publication_resolution_surface_path(play), params: { publication: fields.merge(track_count: "2") }
      end.not_to change(&counts)
      expect(response).to have_http_status(:unprocessable_content)
      expect do
        post preview_independent_publication_resolution_surface_path(play), params: { publication: fields }
      end.not_to change(&counts)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Resolution preview", "2:12")
      token = Nokogiri::HTML(response.body).at_css('input[name="publication_token"]')["value"]
      post confirm_independent_publication_resolution_surface_path(play), params: { publication_token: token, source_checked: "1" }
      expect(response).to have_http_status(:see_other)
      expect(flash[:notice]).to eq("Publication and recording decision saved.")
    end
    expect(Artist.where(mbid: nil).pluck(:name)).to contain_exactly("small signal", "relay")
    expect(Recording.where(mbid: nil).count).to eq(2)
    expect(Song.count).to eq(2)
    expect(Release.where(ingested_from_release_mbid: nil).count).to eq(2)
    expect(CatalogTrackSlot.where(track_mbid: nil).count).to eq(2)
    expect(Release.find_by!(title: "Second signal").primary_type).to eq("standalone")
    second_listener = User.create!(oidc_issuer: OidcClient::ISSUER, oidc_subject: "independent-publication-second-listener")
    second_account = LastfmAccount.associate!(second_listener, "independent-publication-second-listener")
    second_play = Scrobble.create!(user: second_listener, lastfm_account: second_account, played_at: Time.current, payload: solo.payload)
    publication = CanonicalCatalog::IndependentPublication.new(
      "source_url" => "https://open.spotify.com/album/#{'b' * 22}", "title" => "First signal", "type" => "single",
      "date" => "2025-09-17", "track_count" => "1", "credits" => "small signal | #{artist_url}",
      "tracks" => "First signal | 2:12 | https://open.spotify.com/track/#{'b' * 22}")
    expect do
      publication.admit!(listener: second_listener, observation: second_play, expected_head: nil,
        expected_targets: publication.fingerprint(publication.targets), expected_count: 1,
        workspace: RecordingResolution::Workspace.new(second_listener), research: {})
    end.not_to change { [ Artist.count, Song.count, Recording.count, Release.count, CatalogTrackSlot.count ] }
    slot = Release.find_by!(title: "First signal").catalog_track_slots.sole
    expect(RecordingResolution::Ledger.effective(second_listener).find(second_play.id).effective_recording_id).to eq(slot.recording_id)
    expect do
      CatalogTrackSlot.transaction(requires_new: true) do
        CatalogTrackSlot.create!(release: slot.release, recording: slot.recording, medium: slot.medium, position: slot.position, title: slot.title)
      end
    end.to raise_error(ActiveRecord::RecordNotUnique)

    small_signal = Artist.find_by!(name: "small signal")
    expect(small_signal.recordings.pluck(:title)).to contain_exactly("First signal", "Second signal")
    later_mbid = SecureRandom.uuid
    expect do
      CanonicalCatalog::ExternalIdentity.enrich!(provider: "musicbrainz", entity_kind: "artist", external_id: later_mbid,
        corroborating: [ { provider: "spotify", external_id: "aaaaaaaaaaaaaaaaaaaaaa" } ],
        evidence: { "source_url" => "https://musicbrainz.org/artist/#{later_mbid}", "retrieved_at" => Time.current.iso8601,
          "assertions" => { "verified_artist_url" => artist_url } })
    end.not_to change(RecordingResolution::Decision, :count)
    expect(CanonicalCatalog::ExternalIdentity.resolve(provider: "musicbrainz", entity_kind: "artist", external_id: later_mbid)).to eq(small_signal)
    expect(small_signal.reload.mbid).to be_nil
    expect(RecordingResolution::Ledger.effective(listener).where(id: [ solo.id, collaboration.id ]).map(&:effective_recording_id)).not_to include(nil)
    allow(CanonicalCatalog::IndependentPublication).to receive(:enabled?).and_return(false)
    get independent_publication_resolution_surface_path(solo)
    expect(response).to have_http_status(:not_found)
    get resolution_surface_path(solo)
    expect(response.body).to include("Resolved", "First signal")
    get release_path(Release.find_by!(title: "First signal"))
    expect(response.body).to include("Reviewed publication source", "First signal", "1 distinct resolved observation")
    get recording_path(Recording.find_by!(title: "First signal", mbid: nil))
    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include("Partially resolved")
  end
end
