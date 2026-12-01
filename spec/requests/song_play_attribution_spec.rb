require "rails_helper"
require_relative "../support/oidc_flow"

RSpec.describe "Songs and individual plays", type: :request do
  include OidcFlow
  before { prepare_oidc }
  after { restore_oidc }

  it "counts three distinct live performances together and retains a reversible song-only play override" do
    finish_oidc
    listener = User.find_by!(oidc_subject: @subject)
    account = LastfmAccount.associate!(listener, "song-play-fixture")
    song = Song.create!(title: "Northbound", artist_credit: "Signal Fires")
    studio, live_one, live_two = Array.new(3) { Recording.create!(title: "Northbound", mbid: SecureRandom.uuid) }
    versions = [ {}, { "disambiguation" => "Live at Civic Hall, 2023-04-10" },
      { "disambiguation" => "Live at Riverside, 2024-06-19" } ]
    [ studio, live_one, live_two ].zip(versions).each do |recording, source|
      SongRecordingDecision.record!(listener:, recording:, song:, reason: "Reviewed performance evidence", expected_head: nil,
        evidence: { "recording" => source })
      release = Release.create!(title: "Concert program #{recording.id}", catalog_verified_at: Time.current)
      release.catalog_track_slots.create!(recording:, medium: 1, position: 1, title: recording.title, track_mbid: SecureRandom.uuid)
    end
    payload = { "artist_name" => "Signal Fires", "track_name" => "Northbound" }
    plays = Array.new(3) do |index|
      Scrobble.create!(user: listener, lastfm_account: account, payload:, played_at: Time.current - index.days)
    end
    ledger = RecordingResolution::Ledger
    first = ledger.record!(listener:, scrobble: plays.first, scope: :surface, mode: "resolved", reason: "Studio", recording: studio)
    get archive_path(q: "Northbound")
    target = Nokogiri::HTML(response.body).at_css("#archive-play-#{plays.first.id} .table-time a")["href"]
    expect(URI.parse(target).path).to eq(archive_play_path(plays.first))
    get target
    expect(response.body).to include("Inherited from the scrobbling surface", "Live at Civic Hall", "Live at Riverside", "Back to Plays")

    post attribute_archive_play_path(plays.first), params: { choice: "song_only" }
    expect(response).to have_http_status(:see_other)
    individual = RecordingResolution::Decision.order(:id).last
    expect(individual).to have_attributes(song_id: song.id, recording_id: nil, scrobble_id: plays.first.id, mode: "unresolved")
    # A rollback release sees this legacy-shaped head as explicitly unresolved.
    expect(RecordingResolution::Decision.where(scrobble_id: plays.first.id).sole.mode).to eq("unresolved")

    ledger.record!(listener:, scrobble: plays.first, scope: :surface, mode: "resolved", reason: "First concert",
      recording: live_one, expected_head: first.id)
    expect(ledger.effective(listener).find(plays.first.id).explicit_song_id).to eq(song.id)
    expect(ledger.for_recordings(listener, [ live_one.id ]).count(:id)).to eq(2)
    expect(ledger.for_song(listener, song).count(:id)).to eq(3)
    archive_queries = []
    capture = ->(*args) do
      sql = args.last.fetch(:sql)
      archive_queries << sql if sql.include?("effective_resolution") && sql.include?("ORDER BY \"scrobbles\".\"played_at\"")
    end
    ActiveSupport::Notifications.subscribed(capture, "sql.active_record") do
      get archive_path(q: "Northbound", resolution: "unresolved")
    end
    expect(response.body).not_to include("archive-play-#{plays.first.id}")
    # Separate null checks make the planner estimate both independently and sort the archive.
    expect(archive_queries).not_to be_empty
    expect(archive_queries).to all(include("COALESCE(effective_resolution.recording_id, effective_resolution.song_id) IS NULL"))
    get song_path(song)
    expect(response.body).to include("Recording unspecified · 1 play", "3 plays")

    post attribute_archive_play_path(plays.first), params: { choice: live_two.id, head: individual.id }
    expect(ledger.effective(listener).find(plays.first.id).effective_recording_id).to eq(live_two.id)
    override = RecordingResolution::Decision.order(:id).last
    expect do
      post attribute_archive_play_path(plays.first), params: { choice: "inherit", head: individual.id }
    end.not_to change(RecordingResolution::Decision, :count)
    post attribute_archive_play_path(plays.first), params: { choice: "inherit", head: override.id }
    expect(ledger.effective(listener).find(plays.first.id).effective_recording_id).to eq(live_one.id)
    expect(ledger.for_song(listener, song).count(:id)).to eq(3)
    expect(individual.reload.song_id).to eq(song.id)
    expect(plays.first.reload.payload).to eq(payload)
  end

  it "does not reveal a play or allow attribution outside the listener's archive" do
    finish_oidc
    stranger = User.create!(lastfm_username: "song-private-fixture")
    play = stranger.scrobbles.create!(played_at: Time.current, payload: { "track_name" => "Private song" })
    get archive_play_path(play)
    expect(response).to have_http_status(:not_found)
    expect do
      post attribute_archive_play_path(play), params: { choice: "inherit" }
    end.not_to change(RecordingResolution::Decision, :count)
    expect(response).to have_http_status(:not_found)
  end

  it "keeps the earlier checked publication selectable when the reported album ranks first" do
    finish_oidc
    listener = User.find_by!(oidc_subject: @subject)
    account = LastfmAccount.associate!(listener, "vampire-publication-choice")
    evidence = JSON.parse(Rails.root.join("spec/fixtures/recording_resolution/vampire_assessment_715.json").read)
    claims = evidence.fetch("source_claims")
    payload = claims.merge("artist_name" => "Desire", "album_name" => "Dream Girl", "track_name" => "Vampire")
    play = Scrobble.create!(user: listener, lastfm_account: account, payload:, played_at: Time.current)
    surface = RecordingResolution::Ledger.attach!(play)
    group = RecordingResolution::Group.create!(surface_id: surface.id, claims:, version: RecordingResolution::Ledger::VERSION)
    assessment = RecordingResolution::Assessment.create!(group_id: group.id, version: RecordingResolution::Assessment::INTERPRETATION_VERSION,
      actor: "fixture", digest: SecureRandom.hex(32), evidence:)

    get resolution_surface_path(play, assessment: assessment.id)
    page = Nokogiri::HTML(response.body)
    choices = page.at_css("ul.resolution-choices")
    expect(choices.text).to include("Dream Girl", "Dangerous Drug")
    expect(page.at_css('[aria-label="Publication tracklist"]').text).to include("Dream Girl")
    expect(page.at_css('a[href*="song_review=1"]').text).to eq("Review shared song identity")

    earlier = evidence.fetch("construction_editions").find { |edition| edition["title"] == "Dangerous Drug" }
    earlier_mbid = earlier.fetch("media").first.fetch("tracks").find { |track| track["title"] == "Vampire" }.dig("recording", "id")
    get resolution_surface_path(play, assessment: assessment.id, candidate: earlier_mbid, edition: earlier.fetch("id"))
    page = Nokogiri::HTML(response.body)
    expect(page.at_css(".release-comparison").text).to include("Publication to confirm", "Dangerous Drug", "The Judge")
    expect(page.css("input[name=construct_release]").find { |option| option["checked"] }["value"]).to eq(earlier.fetch("id"))
    expect(RecordingResolution::Decision.count).to eq(0)
  end

  it "recognizes an established Song on a second ordinary Vampire resolution" do
    finish_oidc
    listener = User.find_by!(oidc_subject: @subject)
    account = LastfmAccount.associate!(listener, "vampire-incremental")
    evidence = JSON.parse(Rails.root.join("spec/fixtures/recording_resolution/vampire_publications.json").read)
    choices = {
      "Dangerous Drug" => "154a1bc9-eb00-4364-b5ec-0a1934624aa6",
      "Games People Play" => "70a13081-39af-462d-b12e-a19b4542e1b6"
    }
    plays = choices.map do |title, mbid|
      edition = evidence.fetch("construction_editions").find { |item| item["title"] == title }
      claims = { "album_mbid" => edition.fetch("id"), "track_mbid" => mbid, "artist_mbid" => nil }
      play = Scrobble.create!(user: listener, lastfm_account: account, played_at: Time.current,
        payload: claims.merge("artist_name" => "Desire", "album_name" => title, "track_name" => "Vampire"))
      surface = RecordingResolution::Ledger.attach!(play)
      group = RecordingResolution::Group.create!(surface_id: surface.id, claims:, version: RecordingResolution::Ledger::VERSION)
      assessment = RecordingResolution::Assessment.create!(group_id: group.id, version: RecordingResolution::Assessment::INTERPRETATION_VERSION,
        actor: "fixture", digest: SecureRandom.hex(32), evidence: evidence.merge("source_claims" => claims))
      get resolution_surface_path(play, candidate: mbid, assessment: assessment.id, edition: edition.fetch("id"))
      document = Nokogiri::HTML(response.body)
      form = document.at_css("#recording-resolution-confirmation")
      expect(form).to be_present
      song = Song.first
      if song
        song_section = form.at_css('section[aria-labelledby="resolution-song-heading"]')
        expect(song_section.at_css("h2").text).to eq("Song")
        choice = song_section.at_css('input[name="song_association"]')
        expect(choice["checked"]).to be_nil
        expect(song_section.at_css("label")["for"]).to eq(choice["id"])
        link = song_section.at_css("a")
        expect(link).to have_attributes(text: "Vampire")
        expect(link["href"]).to eq(song_path(song))
        expect(link.ancestors("label")).to be_empty
        expect(form.at_css('section[aria-label="Resolution preview"]')["class"]).to eq("resolution-context")
      end
      expect(form.css('input[name="song_association"]')).to be_empty unless song
      plan = CanonicalCatalog::ResolutionPlan.new(assessment, mbid, 1)
      post decide_resolution_surface_path(play), params: { scope: "surface", mode: "resolved",
        assessment_id: assessment.id, recording_mbid: mbid, construct_release: edition.fetch("id"),
        resolution_plan: plan.fingerprint, song_association: song&.id }
      expect(flash[:notice]).to eq("Recording decision saved.")
      play
    end

    song = Song.sole
    expect(song.recordings.pluck(:mbid)).to match_array(choices.values)
    get resolution_surface_path(plays.first)
    rows = Nokogiri::HTML(response.body).css(".review-catalog-context dt").map { |row| row.text.delete_prefix("✓").strip }
    expect(rows).to eq(%w[Artist Song Recording Release])
    get archive_play_path(plays.first)
    page = Nokogiri::HTML(response.body)
    expect(page.at_css('h1 a')["href"]).to eq(song_path(song))
    expect(page.at_css('input[name="choice"][checked]')["value"]).to eq(Recording.find_by!(mbid: choices["Dangerous Drug"]).id.to_s)
    expect(page.at_css('[role="radiogroup"]').text).to include("Dangerous Drug", "Games People Play", "Published")
    album_recording = Recording.find_by!(mbid: choices["Games People Play"])
    early_recording = Recording.find_by!(mbid: choices["Dangerous Drug"])
    ledger = RecordingResolution::Ledger
    expect(ledger.for_recordings(listener, album_recording.id).count(:id)).to eq(1)
    expect(ledger.for_recordings(listener, early_recording.id).count(:id)).to eq(1)
    expect do
      post attribute_archive_play_path(plays.first), params: { choice: album_recording.id }
    end.not_to change(CatalogImport, :count)
    expect(ledger.for_recordings(listener, early_recording.id).count(:id)).to eq(0)
    expect(ledger.for_song(listener, song).count(:id)).to eq(2)
    expect(ledger.for_recordings(listener, album_recording.id).count(:id)).to eq(2)
    expect(ledger.effective(listener).find(plays.last.id).effective_recording_id).to eq(album_recording.id)
  end

  it "keeps the earliest Vampire publication independent of any recording mix or play assignment" do
    finish_oidc
    listener = User.find_by!(oidc_subject: @subject)
    account = LastfmAccount.associate!(listener, "vampire-review")
    evidence = JSON.parse(Rails.root.join("spec/fixtures/recording_resolution/vampire_publications.json").read)
    payload = evidence.fetch("source_claims").merge("artist_name" => "Desire", "album_name" => "Dream Girl", "track_name" => "Vampire")
    play = Scrobble.create!(user: listener, lastfm_account: account, payload:, played_at: Time.current)
    surface = RecordingResolution::Ledger.attach!(play)
    group = RecordingResolution::Group.create!(surface_id: surface.id, claims: evidence.fetch("source_claims"), version: RecordingResolution::Ledger::VERSION)
    assessment = RecordingResolution::Assessment.create!(group_id: group.id, version: RecordingResolution::Assessment::INTERPRETATION_VERSION,
      actor: "fixture", digest: SecureRandom.hex(32), evidence:)
    path = review_song_resolution_surface_path(play)
    get resolution_surface_path(play, section: "evidence", assessment: assessment.id)
    expect(response.body).to include("Review shared song identity", "Games People Play", "Admit this publication for song review")

    mbids = evidence.fetch("candidates").pluck("id")
    expect do
      mbids.each do |mbid|
        plan = CanonicalCatalog::ResolutionPlan.new(assessment, mbid, 0)
        proposal = plan.proposals.find { |option| option.existing.nil? }
        post path, params: { assessment_id: assessment.id, operation: "admit_recording", recording_mbid: mbid,
          edition: plan.edition_id(proposal), plan: plan.fingerprint }
        expect(flash[:notice]).to eq("Song decision saved.")
      end
    end.not_to change(RecordingResolution::Decision, :count)
    recordings = Recording.where(mbid: mbids).to_a
    post path, params: { assessment_id: assessment.id, operation: "associate", recording_ids: recordings.map(&:id),
      reason: "Verified publication programs and reviewed musical identity" }
    song = Song.sole
    expect(song.recordings.pluck(:mbid)).to match_array(mbids)
    [
      [ "Dangerous Drug", "2024-06-14", "https://musicbrainz.org/release/d8d90aba-ddd7-4e0e-9cb1-89261228f20b" ],
      [ "Vampire", "2024-05-21", "https://www.youtube.com/watch?v=HjulIGgLWRw" ]
    ].each do |title, date, url|
      post path, params: { assessment_id: assessment.id, operation: "publication", song_id: song.id,
        publication_title: title, publication_date: date, publication_url: url, reason: "Source supports the song publication" }
    end
    get song_path(song)
    expect(response.body).to include("Earliest supported song publication · Vampire · 2024-05-21")

    post path, params: { assessment_id: assessment.id, operation: "song_only", song_id: song.id }
    effective = RecordingResolution::Ledger.effective(listener).find(play.id)
    expect(effective).to have_attributes(explicit_song_id: song.id, effective_recording_id: nil)

    album_source = evidence.fetch("construction_editions").find { |edition| edition["title"] == "Games People Play" }
    album_recording = recordings.find { |recording| recording.admitted_releases.exists?(title: album_source.fetch("title")) }
    get archive_play_path(play)
    expect(response.body).to include("Recording unspecified", "Attribute this play")
    post attribute_archive_play_path(play), params: { choice: album_recording.id }
    expect(RecordingResolution::Ledger.effective(listener).find(play.id).effective_recording_id).to eq(album_recording.id)
    expect(RecordingResolution::Ledger.for_song(listener, song).count(:id)).to eq(1)
  end
end
