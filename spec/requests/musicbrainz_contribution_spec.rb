require "rails_helper"
require_relative "../support/oidc_flow"

RSpec.describe "MusicBrainz contribution", type: :request do
  include OidcFlow

  before { prepare_oidc }
  after { restore_oidc }

  it "prepares an ordered release editor seed and leaves canonical admission untouched" do
    finish_oidc
    user = User.find_by!(oidc_subject: @subject)
    account = LastfmAccount.associate!(user, "contribution-listener")
    play = Scrobble.create!(user:, lastfm_account: account, played_at: Time.current.change(usec: 0), payload: {
      "artist_name" => "An Example Band", "track_name" => "An Example Track (Live)", "album_name" => "Example Session"
    })
    get contribution_resolution_surface_path(play)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Prepare a MusicBrainz contribution")

    expect do
      post prepare_contribution_resolution_surface_path(play), params: { contribution: {
        title: "Example Session", artist: "An Example Band", date: "2026-10", type: "Single", format: "Digital Media",
        source: "https://example.com/releases/live", tracklist: "An Example Track (Live) | 3:52\nAnother Track (Live) | 5:27"
      } }
    end.to change(MusicbrainzContributionDraft, :count).by(1)
    expect(response).to have_http_status(:see_other)
    follow_redirect!
    expect(response.body).to include("https://musicbrainz.org/release/add", 'name="mediums.0.track.1.length"', 'value="5:27"', 'name="redirect_uri"')
    expect(response.body).not_to include('name="events.0.date.day"')
    expect(RecordingResolution::Decision.count).to eq(0)
  end
end
