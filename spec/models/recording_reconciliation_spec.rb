require "rails_helper"

RSpec.describe RecordingReconciliation do
  it "projects successive joins and unwinds them while retaining source targets and unique release credit" do
    listener = User.create!(oidc_issuer: OidcClient::ISSUER, oidc_subject: "recording-reconciliation", lastfm_username: "reconciliation")
    recordings = [ 402_946, 400_125, 401_100 ].map do |duration|
      Recording.create!(mbid: SecureRandom.uuid, title: "Dangerous Drug", duration_ms: duration)
    end
    first, album, third = recordings
    releases = recordings.each_with_index.map do |recording, index|
      release = Release.create!(title: "Program #{index}", catalog_verified_at: Time.current)
      release.catalog_track_slots.create!(recording:, source_recording_mbid: recording.mbid, medium: 1, position: 1,
        duration_ms: recording.duration_ms, title: recording.title, track_mbid: SecureRandom.uuid)
      release
    end
    source_slots = CatalogTrackSlot.order(:id).map(&:attributes)
    song = Song.create!(title: first.title, artist_credit: "Desire")
    recordings.each do |recording|
      SongRecordingDecision.record!(listener:, recording:, song:, expected_head: nil, reason: "Reviewed Song")
    end
    ledger = RecordingResolution::Ledger
    plays = recordings.each_with_index.map do |recording, index|
      play = listener.scrobbles.create!(played_at: Time.current - index.days,
        payload: { "artist_name" => "Desire", "album_name" => releases[index].title, "track_name" => recording.title })
      ledger.record!(listener:, scrobble: play, scope: :surface, mode: "resolved", reason: "Checked source", recording:)
      play
    end
    individual = ledger.record!(listener:, scrobble: plays.second, scope: :scrobble, mode: "resolved", reason: "Listened",
      recording: album)
    assert_recordings = ->(*ids) { expect(ledger.effective(listener).find(plays.map(&:id)).map(&:effective_recording_id)).to eq(ids) }
    assert_recordings.call(first.id, album.id, third.id)
    review = described_class.preview([ first, album ])
    merge = described_class.reconcile!(user: listener, recordings: [ first, album ], survivor_id: first.id,
      duration_source_id: first.id, reason: "Same mix per listening comparison", expected: review.fetch(:token))
    assert_recordings.call(first.id, first.id, third.id)
    expect(RecordingSourceDecision.resolve(album.mbid)).to eq(first)
    expect(RecordingSourceDecision.resolve_source(album.mbid)).to eq(album)
    expect(CatalogListening.new(ledger.for_recordings(listener, first.id)).total.milliseconds).to eq(805_892)
    configured = ReleaseConfigurationSelection.new(listener, releases.first(2).map(&:id)).memberships
    expect(configured).to contain_exactly([ releases.first.id, first.id ], [ releases.second.id, first.id ])
    expect(configured.map { |_, id| ledger.for_recordings(listener, id).count(:id) }).to eq([ 2, 2 ])
    expect(CatalogListening.new(ledger.for_recordings(listener, configured.map(&:last))).total.plays).to eq(2)

    expanded = described_class.preview([ first, third ])
    successor = described_class.reconcile!(user: listener, recordings: [ first, third ], survivor_id: first.id,
      duration_source_id: album.id, reason: "Checked a third issue of the same mix", expected: expanded.fetch(:token))
    assert_recordings.call(first.id, first.id, first.id)
    expect(first.canonical_duration_ms).to eq(400_125)
    expect(CatalogListening.new(ledger.for_recordings(listener, recordings.map(&:id))).total).to have_attributes(plays: 3, milliseconds: 1_200_375)
    expect(ledger.for_song(listener, song).count(:id)).to eq(3)
    override = ledger.record!(listener:, scrobble: plays.last, scope: :scrobble, mode: "resolved", reason: "Select survivor explicitly",
      recording: first)
    latest = described_class.preview(recordings)
    expect { merge.reverse!(user: listener, reason: "Too early", expected: latest.fetch(:token)) }.to raise_error(ArgumentError)
    successor.reverse!(user: listener, reason: "Separate third recording", expected: latest.fetch(:token))
    assert_recordings.call(first.id, first.id, first.id)
    merge.reverse!(user: listener, reason: "Separate original sources", expected: described_class.preview([ first, album ]).fetch(:token))
    assert_recordings.call(first.id, album.id, first.id)
    expect(ledger.for_song(listener, song).count(:id)).to eq(3)
    expect(CatalogListening.new(ledger.for_recordings(listener, recordings.map(&:id))).total.milliseconds).to eq(1_206_017)
    expect(individual.reload.recording_id).to eq(album.id)
    expect(override.reload.recording_id).to eq(first.id)
    expect(RecordingSourceDecision.resolve(album.mbid)).to eq(album)
    expect(EffectiveRecordingMembership.count).to eq(0)
    expect(CatalogTrackSlot.order(:id).map(&:attributes)).to eq(source_slots)
    expect(recordings.map { |recording| recording.reload.duration_ms }).to eq([ 402_946, 400_125, 401_100 ])
    expect(described_class.count).to eq(4)
  end

  it "retains prior description text while allowing correction and clearing" do
    listener = User.create!(lastfm_username: "version-descriptions")
    recording = Recording.create!(mbid: SecureRandom.uuid, title: "Human Nature")
    first = RecordingDescriptionDecision.record!(user: listener, recording:, description: "Single mix", expected: nil)
    second = RecordingDescriptionDecision.record!(user: listener, recording:, description: "Album mix", expected: first.id)
    expect(recording.version_description).to eq("Album mix")
    expect { RecordingDescriptionDecision.record!(user: listener, recording:, description: "Live", expected: first.id) }
      .to raise_error(ActiveRecord::StaleObjectError)
    RecordingDescriptionDecision.record!(user: listener, recording:, description: first.description, expected: second.id)
    expect(recording.version_description).to eq("Single mix")
    expect(recording.title).to eq("Human Nature")
  end
end
