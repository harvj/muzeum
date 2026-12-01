require "rails_helper"

RSpec.describe RecordingResolution::SongRecognition do
  it "suggests the verified Song across versions and respects a competing Work and other credits" do
    artist = Artist.create!(name: "Signal Fires", mbid: SecureRandom.uuid)
    listener = User.create!(lastfm_username: "song-recognition")
    song = Song.create!(title: "Northbound", artist_credit: artist.name)
    studio = Recording.create!(title: song.title, mbid: SecureRandom.uuid)
    studio.recording_artists.create!(artist:, role: :primary)
    release = Release.create!(title: "Studio Sessions", catalog_verified_at: Time.current)
    release.catalog_track_slots.create!(recording: studio, medium: 1, position: 1, title: studio.title, track_mbid: SecureRandom.uuid)
    work = SecureRandom.uuid
    relationship = ->(id) { { "target_type" => "work", "type" => "performance", "target" => { "id" => id } } }
    SongRecordingDecision.record!(listener:, recording: studio, song:, expected_head: nil, reason: "Verified studio recording",
      evidence: { "recording" => { "relationships" => [ relationship.call(work) ] } })
    incoming = ->(title, credited_artist, work_id = nil) do
      mbid = SecureRandom.uuid
      candidate = { "id" => mbid, "title" => title, "artist-credit" => [ { "artist" => { "id" => credited_artist } } ],
        "relationships" => (work_id ? [ relationship.call(work_id) ] : []) }
      assessment = RecordingResolution::Assessment.new(evidence: { "candidates" => [ candidate ] })
      described_class.new(assessment, mbid).candidates
    end

    [ "Northbound (live at Civic Hall)", "Northbound (acoustic version)", "Northbound (alternate remix)" ].each do |title|
      expect(incoming.call(title, artist.mbid)).to eq([ song ])
    end
    expect(incoming.call("Alternate caption", artist.mbid, work)).to eq([ song ])
    expect(incoming.call("Northbound (live)", artist.mbid, SecureRandom.uuid)).to be_empty
    expect(incoming.call("Northbound", SecureRandom.uuid)).to be_empty
  end
end
