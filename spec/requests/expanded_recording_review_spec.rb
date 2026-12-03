require "rails_helper"
require_relative "../support/oidc_flow"
require_relative "../support/discovery_replay"

RSpec.describe "Expanded recording review", type: :request do
  include OidcFlow
  before { prepare_oidc }
  after { restore_oidc }

  it "discovers an alternate take from a complete expanded program and retains its evidence as an optional membership" do
    finish_oidc
    user = User.find_by!(oidc_subject: @subject)
    LastfmAccount.associate!(user, "alternate-take")
    album = "Fixture Album"
    title = "Beyond the Sun"
    artist = "Fixture Artist"
    artist_id, group_id, base_id, expanded_id, studio_id, alternate_id = Array.new(6) { SecureRandom.uuid }
    credit = [ { "name" => artist, "artist" => { "name" => artist, "id" => artist_id } } ]
    studio = { "title" => title, "id" => studio_id, "length" => 334_000, "artist-credit" => credit }
    alternate = studio.merge("title" => "#{title} (Alternate Take)", "id" => alternate_id, "length" => 309_000)
    tracks = [ studio, studio.merge("id" => SecureRandom.uuid, "title" => "Second track"), alternate ]
    slots = tracks.map.with_index(1) { |recording, position| { "id" => SecureRandom.uuid, "position" => position,
      "length" => recording["length"], "title" => recording["title"], "recording" => recording } }
    group_data = { "id" => group_id, "title" => album, "primary-type" => "Album", "first-release-date" => "1976" }
    common = { "title" => album, "release-group" => group_data, "artist-credit" => credit, "status" => "Official" }
    original = common.merge("id" => base_id, "date" => "1976", "country" => "US", "media" =>
      [ { "position" => 1, "format" => "Vinyl", "track-count" => 2, "tracks" => slots.first(2) } ])
    expanded = common.merge("id" => expanded_id, "date" => "2008-07-03", "country" => "XE", "media" =>
      [ { "position" => 1, "format" => "CD", "track-count" => 3, "tracks" => slots } ])
    references = [ original, expanded ].map do |data|
      data.merge("media" => data["media"].map { |medium| medium.except("tracks") })
    end
    source = alternate.merge("releases" => [ references.last ], "relations" => [
      { "type" => "recorded at", "target-type" => "place", "begin" => "1976-01-19", "end" => "1976-01-21",
        "place" => { "name" => "Fixture Studios", "id" => SecureRandom.uuid } }
    ])
    play = Scrobble.create!(user:, lastfm_account: user.source_account, played_at: Time.current,
      payload: { artist_name: artist, album_name: album, track_name: "#{title} - alternate" })
    surface = RecordingResolution::Ledger.attach!(play)
    group = RecordingResolution::Group.create!(surface_id: surface.id, claims: {}, version: RecordingResolution::Ledger::VERSION)
    previous = RecordingResolution::Assessment.create!(group_id: group.id, actor: "fixture",
      version: RecordingResolution::Assessment::INTERPRETATION_VERSION, digest: SecureRandom.hex(32),
      evidence: { "candidates" => [], "construction_editions" => [ original ] })
    provider = DiscoveryReplay::Session.new({ "releases" => { base_id => original, expanded_id => expanded },
      "collections" => { group_id => references }, "recording_releases" => { alternate_id => [ references.last ] }, "searches" => {} },
      { "candidates" => [ studio ], "verified_recording" => source, "release_search" => "unused" })
    provider.define_singleton_method(:current_request) { { "endpoint" => paths.last } }

    store_request = CatalogImport.create!(kind: "release_construction", entity_id: group.id, state: "imported", due_at: Time.current)
    edition = CanonicalCatalog::Edition.new(original, base_id)
    release = CanonicalCatalog::Store.new(store_request, Struct.new(:provenance).new([])).release(original, edition.slots, strict_collection: true)
    song = Song.create!(title:, artist_credit: artist)
    SongRecordingDecision.record!(listener: user, recording: Recording.find_by!(mbid: studio_id), song:,
      expected_head: nil, reason: "Established original performance")

    post investigate_resolution_surface_path(play), params: { reassess: "1", assessment_id: previous.id }
    work = CatalogImport.latest(RecordingResolution::Investigation::KIND, group.id)
    CanonicalCatalog::Processor.new(work, session_factory: ->(*) { provider }).call
    assessment = RecordingResolution::Assessment.where(group_id: group.id).order(:id).last!
    expect(provider.paths).to include("/ws/2/release/#{expanded_id}")
    expect(assessment.evidence.fetch("candidates").pluck("id")).to include(alternate_id)
    get resolution_surface_path(play, candidate: alternate_id)
    form = Nokogiri::HTML(response.body).at_css(".resolution-confirmation")
    expect(form.text).to include("2 tracks")
    expect(response.body).not_to include("Recording session reported by MusicBrainz")
    expect(response.body).to include("2008")
    fields = form.css('input[type="hidden"]').to_h { |input| [ input["name"], input["value"] ] }
    expect(form.at_css('input[name="song_association"][value="' + song.id.to_s + '"]')).to be_present
    post form["action"], params: fields.merge(song_association: song.id)
    expect(flash[:notice]).to eq("Recording decision saved.")
    expect(release.reload.catalog_track_slots.base_sequence.pluck(:source_recording_mbid)).to contain_exactly(*tracks.first(2).pluck("id"))
    membership = release.catalog_track_slots.additional_appearances.sole
    expect(membership).to have_attributes(source_recording_mbid: alternate_id, edition_mbid: expanded_id, appearance_date: "2008-07-03")
    expect(song.recordings.ids).to include(membership.recording_id)
    get recording_path(membership.recording)
    expect(response.body).to include("1976-01-19 to 1976-01-21", "2008-07-03", "Fixture Studios")
    get release_edition_evidence_path(release)
    expect(Nokogiri::HTML(response.body).css("section.resolution-context ol li").size).to eq(3)
  end
end
