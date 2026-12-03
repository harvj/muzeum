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
      year, month, day = edition.fetch("date").split("-").map(&:to_i)
      release = Release.create!(title:, catalog_verified_at: Time.current, ingested_from_release_mbid: edition.fetch("id"),
        release_year: year, release_month: month, release_day: day)
      slot = release.catalog_track_slots.create!(recording:, title: recording.title, track_mbid: track.fetch("id"), position: track.fetch("position"),
        duration_ms: track.fetch("length"), source_recording_mbid: recording.mbid, medium: 1)
      imported = CatalogImport.create!(kind: "release_construction", entity_id: recording.id, due_at: Time.current, state: "imported", context: {})
      CatalogRevision.create!(catalog_import: imported, entity_type: "Release", entity_id: release.id, evidence: {
        "edition_mbid" => edition.fetch("id"), "track_count" => 1,
        "tracklist_digest" => Digest::SHA256.hexdigest([ [ slot.medium, slot.position, recording.mbid ] ].to_json)
      })
      recording
    end
    first, other = recordings
    third = Recording.create!(title: first.title, mbid: SecureRandom.uuid, duration_ms: 399_000)
    third_release = Release.create!(title: "Third canonical publication", catalog_verified_at: Time.current)
    third_release.catalog_track_slots.create!(recording: third, title: third.title, track_mbid: SecureRandom.uuid, position: 1, medium: 1)
    RecordingDescriptionDecision.record!(user: listener, recording: third, description: "Third version", expected: nil)
    source_slots = CatalogTrackSlot.order(:id).map(&:attributes)
    play = Scrobble.create!(user: listener, lastfm_account: listener.source_account, played_at: Time.current,
      payload: { "artist_name" => "Desire", "track_name" => "Dangerous Drug", "album_name" => "Games People Play" })
    surface = RecordingResolution::Ledger.attach!(play)
    claims = play.payload.slice(*RecordingResolution::PilotRunner::CLAIM_FIELDS)
    group = RecordingResolution::Group.create!(surface_id: surface.id, version: RecordingResolution::Ledger::VERSION, claims:)
    candidates = evidence.fetch("construction_editions").flat_map { |edition| edition.fetch("media") }
      .flat_map { |medium| medium.fetch("tracks") }.pluck("recording").select { |source| recordings.map(&:mbid).include?(source["id"]) }
      .uniq { |source| source["id"] }
    external = candidates.first.deep_dup.merge("id" => SecureRandom.uuid, "length" => 398_000)
    candidates += [ candidates.first.deep_dup.merge("id" => third.mbid, "length" => third.duration_ms), external ]
    assessment = RecordingResolution::Assessment.create!(group_id: group.id,
      version: RecordingResolution::Assessment::INTERPRETATION_VERSION, digest: SecureRandom.hex(32), actor: "fixture",
      evidence: { "source_claims" => claims, "candidates" => candidates })
    3.times do |index|
      Scrobble.create!(user: listener, lastfm_account: listener.source_account, played_at: play.played_at - (index + 1).hours, payload: play.payload)
    end
    alternate_play = Scrobble.create!(user: listener, lastfm_account: listener.source_account, played_at: play.played_at - 4.hours,
      payload: play.payload.merge("album_name" => "Dangerous Drug"))
    alternate_surface = RecordingResolution::Ledger.attach!(alternate_play)
    alternate_group = RecordingResolution::Group.create!(surface_id: alternate_surface.id, version: RecordingResolution::Ledger::VERSION, claims:)
    alternate_assessment = RecordingResolution::Assessment.create!(group_id: alternate_group.id, version: assessment.version,
      digest: SecureRandom.hex(32), actor: "fixture", evidence: assessment.evidence)
    song = Song.create!(title: "Dangerous Drug", artist_credit: "Desire")
    SongRecordingDecision.record!(listener:, recording: first, song:, reason: "Existing Song association", expected_head: nil)
    get archive_path
    archive_link = Nokogiri::HTML(response.body).css("a[data-plays-review]").find { |link| link["href"].start_with?("/resolution/#{play.id}?") }
    plays_review = Rack::Utils.parse_query(URI.parse(archive_link["href"]).query).fetch("plays_review")
    get resolution_surface_path(play, assessment: assessment.id, candidate: other.mbid, plays_review:)
    expect(response).to have_http_status(:ok)
    page = Nokogiri::HTML(response.body)
    button = page.at_css("#review-candidates button.secondary-action")
    expect(button.text.squish).to eq("Merge 3 recordings")
    expect(button.parent["method"]).to eq("get")
    ordinary_rows = ->(document) do
      document.css("#review-candidates .resolution-option").reject do |row|
        row.ancestors('section[aria-label="Attribute plays to an existing recording"]').any?
      end
    end
    expect(ordinary_rows.call(page).size).to eq(4)
    expect(page.css("#review-candidates .resolution-option a").any? { |choice| choice["href"].include?(external.fetch("id")) }).to be(true)
    get button.parent["action"], params: { with: button.parent.css('input[name="with[]"]').map { |input| input["value"] },
      resolution_return: button.parent.at_css('input[name="resolution_return"]')["value"] }
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Third version", "Third canonical publication", "6:39")
    expect(RecordingReconciliation.count).to eq(0)
    exclude = Nokogiri::HTML(response.body).css("a").find { |link| link["aria-label"]&.include?("Exclude Dangerous Drug, 6:39") }
    get exclude["href"]
    expect(response).to have_http_status(:ok)
    form = Nokogiri::HTML(response.body)
    token = form.at_css('input[name="expected"]')["value"]
    expect(form.at_css('input[name="survivor_id"][checked]')["value"]).to eq(first.id.to_s)
    confirm = form.at_css('input[name="selected[]"]').ancestors('form').first
    expect(confirm.at_css("button.resolution-primary").text).to eq("Confirm same recording")
    expect(confirm.css('input[name="selected[]"]').map { |input| input["value"] }).to match_array([ first.id, other.id ].map(&:to_s))
    post confirm["action"], params: { with: confirm.css('input[name="with[]"]').map { |input| input["value"] },
      selected: [ first.id, other.id ], survivor_id: first.id, duration_source_id: other.id,
      expected: token, resolution_return: form.at_css('input[name="resolution_return"]')["value"],
      reason: "Owner listening comparison confirms the same mix" }
    expect(response).to redirect_to(resolution_surface_path(play, assessment: assessment.id, candidate: other.mbid, plays_review:, anchor: "review-candidates"))
    follow_redirect!
    page = Nokogiri::HTML(response.body)
    expect(ordinary_rows.call(page).size).to eq(3)
    expect(page.css("a").map(&:text)).to include("Dangerous Drug", "Games People Play")
    expect(page.at_css("#review-candidates button.secondary-action").text.squish).to eq("Merge 2 recordings")
    expect(third.reload.effective_recording).to eq(third)
    expect(CatalogTrackSlot.order(:id).map(&:attributes)).to eq(source_slots)
    expect(page.css('section[aria-label="Established canonical release"] h3').map(&:text)).to eq([ "Dangerous Drug", "Games People Play" ])
    expect(page.css('section[aria-label="Established canonical release"] .review-track-match').size).to eq(2)
    submission = page.at_css("#recording-resolution-confirmation")
    values = submission.css('input[type="hidden"][name]').to_h { |input| [ input["name"], input["value"] ] }
    expect(values.fetch("recording_mbid")).to eq(other.mbid)
    expect(submission.at_css('input[name="song_association"]')).to be_nil
    allow(CatalogImport).to receive(:request!).and_call_original
    post submission["action"], params: values.merge("song_association" => song.id)
    expect(response).to redirect_to(archive_path(resolution: "all", restore: "resolved"))
    expect(CatalogImport).not_to have_received(:request!)
    ledger = RecordingResolution::Ledger
    expect(ledger.for_recordings(listener, first.id).count(:id)).to eq(4)
    expect(RecordingResolution::Decision.last.recording_id).to eq(other.id)
    expect(RecordingResolution::Decision.last.evidence.fetch("source_recording_mbid")).to eq(other.mbid)

    get resolution_surface_path(alternate_play, assessment: alternate_assessment.id, candidate: first.mbid)
    submission = Nokogiri::HTML(response.body).at_css("#recording-resolution-confirmation")
    values = submission.css('input[type="hidden"][name]').to_h { |input| [ input["name"], input["value"] ] }
    expect(values.fetch("recording_mbid")).to eq(first.mbid)
    post submission["action"], params: values
    expect(response).to redirect_to(resolution_surface_path(alternate_play))
    expect(CatalogImport).not_to have_received(:request!)
    expect(ledger.for_recordings(listener, first.id).count(:id)).to eq(5)
    releases = [ first, other ].flat_map { |recording| recording.admitted_releases.ids }
    memberships = ReleaseConfigurationSelection.new(listener, releases).memberships
    expect(memberships.map { |_, id| ledger.for_recordings(listener, id).count(:id) }).to eq([ 5, 5 ])
    get recording_path(other)
    expect(response.body).to include("Effective recording")
    get recording_identity_path(first)
    expect(response.body).to include("Reverse the latest reconciliation")
    token = Nokogiri::HTML(response.body).at_css('input[name="expected"]')["value"]
    post reverse_recording_identity_path(first), params: { expected: token, reason: "Retest distinct identities" }
    expect(response).to redirect_to(recording_path(first))
    expect(RecordingSourceDecision.resolve(other.mbid)).to eq(other)
    expect(ledger.for_recordings(listener, other.id).count(:id)).to eq(4)
    expect(ledger.for_recordings(listener, first.id).count(:id)).to eq(1)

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
      expect(Nokogiri::HTML(response.body).css("li .recording-version-description").map(&:text)).to include("Single mix", "Album mix")
      get recording_path(recordings.first)
      expect(Nokogiri::HTML(response.body).at_css("h1 .recording-version-description").text).to eq("Single mix")
      expect(song.recordings.ids).to match_array(recordings.map(&:id))
      expect(recordings.map { |recording| recording.effective_recording.id }).to eq(recordings.map(&:id))
    end
    expect(RecordingReconciliation.count).to eq(0)
  end
end
