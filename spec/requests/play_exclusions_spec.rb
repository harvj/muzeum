require "rails_helper"
require_relative "../support/oidc_flow"
require_relative "../support/additional_recording_fixture"

RSpec.describe "Individual play exclusion", type: :request do
  include OidcFlow
  include AdditionalRecordingFixture
  before { prepare_oidc; finish_oidc }
  after { restore_oidc }

  it "applies one durable decision to play counts, charts and summary without changing the source" do
    user = User.find_by!(oidc_subject: @subject)
    account = LastfmAccount.associate!(user, "play-owner")
    release, _, mbid, edition = seed_additional_recording_release
    post admit_edition_track_release_path(release), params: { source_recording_mbid: mbid, edition_mbid: edition.fetch("id"),
      release_revision_id: RecordingResolution::ReleaseTracklist.new(release).revision.id }
    recording = Recording.find_by!(mbid:)
    payload = { artist_name: "Songs: Ohia", album_name: release.title, track_name: recording.title }
    plays = [ 3.days.ago, 2.days.ago, 1.day.ago ].map { |played_at| account.scrobbles.create!(user:, played_at:, payload:) }
    RecordingResolution::Ledger.record!(listener: user, scrobble: plays.first, scope: :surface, mode: "resolved", reason: "Fixture", recording:)
    patch track_listening_release_path(release), params: { decision: "include", recording_id: recording.id }
    original = plays.map { |play| play.reload.attributes }
    cursor = plays.second.id
    get archive_path(q: "Greenbrier", before: cursor)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Remove play of Greenbrier")
    get archive_summary_path
    expect(Nokogiri::HTML(response.body).at_css(".stat strong").text).to eq("3")
    get release_path(release)
    expect(response.body).to include("3 distinct resolved observations")

    expect {
      2.times do
        delete archive_play_path(plays.second), params: { q: "Greenbrier", before: cursor }
        expect(response).to redirect_to(archive_path(q: "Greenbrier", before: cursor))
      end
    }.to change(PlayExclusion, :count).by(1)
    expect(plays.map { |play| play.reload.attributes }).to eq(original)
    expect(RecordingResolution::Ledger.for_recordings(user, [ recording.id ]).ids.size).to eq(2)
    follow_redirect!
    expect(response).to have_http_status(:ok)
    expect(Nokogiri::HTML(response.body).css(".play-row").size).to eq(1)
    get archive_summary_path
    expect(Nokogiri::HTML(response.body).at_css(".stat strong").text).to eq("2")
    get recording_path(recording)
    expect(response.body).to include("2 resolved listening observations")
    get artist_path(recording.artists.first)
    expect(response.body).to include("2 resolved plays")
    get release_path(release, range: "30d", grouping: "days")
    expect(response.body).to include("2 distinct resolved observations")
    patch track_listening_release_path(release), params: { decision: "exclude", recording_id: recording.id }
    get release_path(release)
    expect(response.body).to include("0 distinct resolved observations")
    expect(RecordingResolution::Ledger.for_recordings(user, [ recording.id ]).ids.size).to eq(2)
  end

  it "replaces the filtered list only after a successful removal and rejects forged requests" do
    user = User.find_by!(oidc_subject: @subject)
    account = LastfmAccount.associate!(user, "play-form-owner")
    play = account.scrobbles.create!(user:, played_at: Time.current, payload: { track_name: "Filter match" })
    original = ActionController::Base.allow_forgery_protection
    begin
      ActionController::Base.allow_forgery_protection = true
      expect { delete archive_play_path(play) }.not_to change(PlayExclusion, :count)
      expect(response).to have_http_status(:unprocessable_content)
    ensure
      ActionController::Base.allow_forgery_protection = original
    end

    delete archive_play_path(play), params: { q: "Filter match" }, headers: { "Accept" => "text/vnd.turbo-stream.html" }
    expect(response.media_type).to eq("text/vnd.turbo-stream.html")
    expect(response.body).to include('target="archive_dashboard"', "One play removed", "No listening observations match this search.")
    expect(response.body).not_to include("Remove play of Filter match")
  end

  it "denies another archive's observation even if the listener can read that archive" do
    listener = User.find_by!(oidc_subject: @subject)
    owner = User.create!(oidc_subject: "other-owner")
    account = LastfmAccount.associate!(owner, "other-play-source")
    LastfmAccount.associate!(listener, account.username)
    play = account.scrobbles.create!(user: owner, played_at: Time.current, payload: { track_name: "Shared play" })
    get archive_path
    expect(response.body).to include("Shared play")
    expect(response.body).not_to include("Remove play of Shared play")
    expect { delete archive_play_path(play) }.not_to change(PlayExclusion, :count)
    expect(response).to have_http_status(:not_found)
    delete session_path
    expect { delete archive_play_path(play) }.not_to change(PlayExclusion, :count)
    expect(response).to redirect_to(root_path)
  end
end
