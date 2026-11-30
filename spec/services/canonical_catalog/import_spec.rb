require "rails_helper"
require_relative "../../support/catalog_fixtures"

RSpec.describe CanonicalCatalog::Processor do
  include CatalogFixtures
  include ActiveSupport::Testing::TimeHelpers

  let(:session) { CatalogFixtures::Session.new }
  let(:listener) { User.create!(oidc_issuer: OidcClient::ISSUER, oidc_subject: "catalog-listener", lastfm_username: "catalog-source") }
  let(:recording) { Recording.create!(mbid: CatalogFixtures::IDS[:studio], title: "Signals") }

  def process(request)
    described_class.new(request, session_factory: ->(*) { session }).call
    request.reload
  end

  it "reuses and creates the complete ordered Influence credit on repeated verified imports" do
    edition = JSON.parse(Rails.root.join("spec/fixtures/musicbrainz/releases/lady_wood_vinyl.json").read)
    data = edition.fetch("media").flat_map { |medium| medium.fetch("tracks") }
      .find { |track| track["title"] == "Influence" }.fetch("recording")
    tove_data, wiz_data = data.fetch("artist-credit").map { |credit| credit.fetch("artist") }
    tove = Artist.create!(mbid: tove_data.fetch("id"), name: tove_data.fetch("name"))
    entry = CanonicalCatalog::Store.recording!(data)
    request = CatalogImport.request!("recording", entry.id)

    expect do
      CanonicalCatalog::Store.new(request, session).recording(data)
    end.to change(Artist, :count).by(1).and change(RecordingArtist, :count).by(2)
    wiz = Artist.find_by!(mbid: wiz_data.fetch("id"))
    expect(entry.reload.recording_artists.pluck(:position, :artist_id)).to eq([ [ 1, tove.id ], [ 2, wiz.id ] ])
    expect(entry.artists.pluck(:id)).to eq([ tove.id, wiz.id ])
    expect(CatalogRevision.find_by!(entity_type: "Recording", entity_id: entry.id).evidence.fetch("artist_credit"))
      .to eq([
        { "artist_mbid" => tove.mbid, "credited_name" => "Tove Lo", "join_phrase" => " feat. " },
        { "artist_mbid" => wiz.mbid, "credited_name" => "Wiz Khalifa", "join_phrase" => "" }
      ])
    request.update!(state: "imported")
    refresh = CatalogImport.request!("recording", entry.id)
    expect do
      CanonicalCatalog::Store.new(refresh, session).recording(data)
    end.not_to change { [ Artist.count, Recording.count, RecordingArtist.count ] }
    alias_evidence = data.deep_dup
    alias_evidence["artist-credit"].last["name"] = "Wiz"
    refresh.update!(state: "imported")
    alias_request = CatalogImport.request!("recording", entry.id)
    CanonicalCatalog::Store.new(alias_request, session).recording(alias_evidence)
    surface = RecordingResolution::RealCorpusEvaluation::Observation.new(artist: "Wiz", album: "Lady Wood", track: "Influence")
    expect(RecordingResolution::LocalCandidates.catalog_identity(surface)).to include(artist_mbid: wiz.mbid)
    ranking = RecordingResolution::Ranking.call(surface, { "candidates" => [ data ],
      "canonical_artist_mbid" => wiz.mbid }, source_hints: true)
    expect(ranking.first.dig("inputs", "artist_name", "state")).to eq("positive")
    [ tove, wiz ].each do |artist|
      surface = RecordingResolution::RealCorpusEvaluation::Observation.new(artist: artist.name, album: "Lady Wood", track: "Influence")
      expect(RecordingResolution::LocalCandidates.catalog_identity(surface)).to include(artist_mbid: artist.mbid, recording_mbid: entry.mbid)
    end
  end

  it "reads legacy zero-based release positions in source order without changing recording credits" do
    artists = %w[First Second].map { |name| Artist.create!(name:, mbid: SecureRandom.uuid) }
    release = Release.create!(title: "Independent credit order")
    ReleaseArtist.create!(release:, artist: artists.last, position: 2)
    ReleaseArtist.create!(release:, artist: artists.first, position: 1)
    RecordingArtist.create!(recording:, artist: artists.last, position: 1)

    expect(release.release_artists.pluck(:position, :artist_id)).to eq([ [ 1, artists.first.id ], [ 2, artists.last.id ] ])
    expect(release.artists.pluck(:name)).to eq(%w[First Second])
    expect(recording.artists.pluck(:name)).to eq([ "Second" ])
    expect(artists.last.releases).to include(release)
    expect(ReleaseArtist.connection.select_values("SELECT position FROM release_artists ORDER BY position")).to eq([ 0, 1 ])
  end

  it "admits one contextual edition with a complete multi-disc listing and no new plays" do
    observation = catalog_observation(listener)
    original = observation.attributes
    decision = RecordingResolution::Ledger.record!(listener:, scrobble: observation, scope: :surface, mode: "resolved",
      recording:, reason: "Confirmed studio recording")
    request = CatalogImport.request!("recording", recording.id, "album" => "Night Drive", "observed_edition_mbid" => CatalogFixtures::IDS[:edition])

    expect { process(request) }.not_to change(Scrobble, :count)
    expect(request.state).to eq("imported")
    release = Release.find_by!(ingested_from_release_mbid: CatalogFixtures::IDS[:edition])
    expect(release.catalog_track_slots.order(:medium, :position).pluck(:medium, :position, :title)).to eq(
      [ [ 1, 1, "Signals" ], [ 1, 2, "Different Song" ], [ 2, 1, "Signals" ] ])
    expect(Release.count).to eq(1)
    expect(Recording.count).to eq(2)
    expect(Artist.count).to eq(1)
    expect(session.paths.grep(%r{/release/}).size).to eq(1)
    expect(observation.reload.attributes).to eq(original)
    expect(RecordingResolution::Decision.sole).to eq(decision)
    expect(RecordingResolution::Ledger.effective(listener).find(observation.id).effective_recording_id).to eq(recording.id)

    refresh = CatalogImport.request!("release", release.id)
    expect { process(refresh) }.not_to change(CatalogTrackSlot, :count)
    expect(refresh.state).to eq("imported")
    expect(Release.count).to eq(1)
  end

  it "preserves the resolved recording while an incomplete release stays pending" do
    observation = catalog_observation(listener)
    decision = RecordingResolution::Ledger.record!(listener:, scrobble: observation, scope: :scrobble, mode: "resolved",
      recording:, reason: "Confirmed recording")
    edition = session.edition
    edition["media"].first["tracks"].pop
    allow(session).to receive(:edition).and_return(edition)
    expect(process(CatalogImport.request!("recording", recording.id)).state).to eq("incomplete")
    expect(Release.count).to eq(0)
    expect(recording.reload.artists.pluck(:name)).to eq([ "Night Lines" ])
    expect(RecordingResolution::Decision.sole).to eq(decision)
  end

  it "keeps conflicting track order pending without blocking a separate verified single" do
    album = session.edition
    alternate = album.deep_dup
    alternate["id"] = SecureRandom.uuid
    alternate["media"].first["tracks"].first(2).each { |track| track["position"] = 3 - track["position"] }
    single = album.deep_dup
    single["id"] = SecureRandom.uuid
    single["title"] = "Signals"
    single["release-group"].merge!("id" => SecureRandom.uuid, "primary-type" => "Single")
    single["media"] = [ single["media"].first.merge("track-count" => 1, "tracks" => [ single["media"].first["tracks"].first ]) ]
    all_editions = [ album, alternate, single ].index_by { |edition| edition["id"] }
    recording_data = album["media"].first["tracks"].first["recording"].merge("releases" =>
      all_editions.values.map { |edition| edition.slice("id", "title") })
    allow(session).to receive(:get) do |_provider, path, params:, &projection|
      id = path.split("/").last
      { "data" => projection.call(all_editions.fetch(id) { recording_data }) }
    end
    expect(process(CatalogImport.request!("recording", recording.id)).state).to eq("incomplete")
    expect(recording.admitted_releases.pluck(:title)).to eq([ "Signals" ])
    expect(Release.count).to eq(1)
  end

  it "preserves later release appearances outside the base slots and retains source tags" do
    original = session.edition
    later = original.deep_dup
    later.merge!("id" => SecureRandom.uuid, "date" => "2020-08-21", "tags" => [ { "name" => "alternative rock", "count" => 2 } ])
    bonus = later["media"].last["tracks"].first.deep_dup
    bonus.merge!("id" => SecureRandom.uuid, "position" => 2, "title" => "Bonus track")
    bonus["recording"].merge!("id" => SecureRandom.uuid, "title" => "Bonus track")
    later["media"].last["tracks"] << bonus
    later["media"].last["track-count"] += 1
    documents = [ original, later ].index_by { |edition| edition.fetch("id") }
    documents[recording.mbid] = original["media"].first["tracks"].first["recording"].merge(
      "releases" => documents.values.map { |edition| edition.except("media") },
      "tags" => [ { "name" => "indie rock", "count" => 1 } ]
    )
    allow(session).to receive(:get) do |_provider, path, params:, &projection|
      { "data" => projection.call(documents.fetch(path.split("/").last)) }
    end

    request = process(CatalogImport.request!("recording", recording.id))
    expect(request.state).to eq("imported")
    expect(Release.sole.catalog_track_slots.base_sequence.size).to eq(3)
    expect(Release.sole.catalog_track_slots.additional_appearances).to be_empty
    expect(Recording.exists?(mbid: bonus.dig("recording", "id"))).to be(false)

    bonus_recording = Recording.create!(mbid: bonus.dig("recording", "id"), title: "Bonus track")
    documents[bonus_recording.mbid] = bonus["recording"].merge("releases" => [ later.except("media") ])
    allow(session).to receive(:get).with(:musicbrainz, "/ws/2/release", params: anything) do |*_, &projection|
      { "data" => projection.call("release-count" => 2, "releases" => [ original, later ]) }
    end
    original_request = request
    request = process(CatalogImport.request!("recording", bonus_recording.id))
    expect(request.state).to eq("incomplete")
    expect(Release.sole.catalog_track_slots.additional_appearances).to be_empty
    evidence = CatalogRevision.find_by!(catalog_import: request, entity_type: "Release").evidence
    expect(evidence.fetch("checked_recording_appearances").last.fetch("additional_tracks")).to contain_exactly(
      include("recording_mbid" => bonus.dig("recording", "id"), "edition_appearance_date" => "2020-08-21")
    )
    recording_evidence = CatalogRevision.find_by!(catalog_import: original_request, entity_type: "Recording", entity_id: recording.id).evidence
    expect(recording_evidence.dig("musicbrainz", "tags")).to eq([ { "name" => "indie rock", "count" => 1 } ])
  end

  it "refreshes previously verified metadata and preserves missing fields and separately corrected values" do
    artist = Artist.create!(mbid: CatalogFixtures::IDS[:artist], name: "Night Lines")
    first = CatalogImport.request!("artist", artist.id)
    expect(CatalogImport.request!("artist", artist.id)).to eq(first)
    process(first)
    artist.update!(name: "Reviewed spelling")
    session.artist_data = session.artist_data.merge("country" => nil, "name" => "New provider spelling")
    process(CatalogImport.request!("artist", artist.id))

    expect(artist.reload.attributes.values_at("name", "country")).to eq([ "Reviewed spelling", "US" ])
    expect(CatalogRevision.order(:id).last.evidence["conflicts"]).to eq("name" => [ "Reviewed spelling", "New provider spelling" ])
    session.artist_data = session.artist_data.merge("country" => "GB")
    process(CatalogImport.request!("artist", artist.id))
    expect(artist.reload.country).to eq("GB")
    expect(CatalogRevision.order(:id).last.evidence["changes"]).to eq("country" => [ "US", "GB" ])
  end

  it "leaves compilation appearances outside automatic admission" do
    edition = session.edition
    edition.fetch("release-group")["secondary-types"] = [ "Compilation" ]
    allow(session).to receive(:edition).and_return(edition)
    expect(process(CatalogImport.request!("recording", recording.id)).state).to eq("incomplete")
    expect(Release.count).to eq(0)
  end

  it "checks provider evidence for one authorized observation without assigning a recording" do
    observation = catalog_observation(listener)
    surface = RecordingResolution::Ledger.attach!(observation)
    request = CatalogImport.request!("assessment", surface.id, "observation_id" => observation.id, "requester_id" => listener.id)

    expect { process(request) }.not_to change(RecordingResolution::Decision, :count)
    expect(request.state).to eq("incomplete")
    evidence = RecordingResolution::Ledger.assessments(listener).sole.evidence
    expect(evidence).to include("review_mbid" => CatalogFixtures::IDS[:studio])
    expect(evidence).not_to have_key("discogs")
    expect(Release.count).to eq(0)

    next_request = CatalogImport.request!("assessment", surface.id, request.context)
    listener.user_lastfm_accounts.active.sole.revoke!
    session.paths.clear
    expect(process(next_request).state).to eq("incomplete")
    expect(session.paths).to be_empty
  end

  it "retries a transient provider failure without changing the protected decision" do
    freeze_time do
      observation = catalog_observation(listener)
      decision = RecordingResolution::Ledger.record!(listener:, scrobble: observation, scope: :surface, mode: "resolved",
        recording:, reason: "Confirmed recording")
      request = CatalogImport.request!("recording", recording.id, "album" => "Night Drive")
      allow(session).to receive(:get).and_wrap_original do |original, provider, path, **options|
        if path.start_with?("/ws/2/release/") && request.attempts.zero?
          raise RecordingResolution::ProviderError.new("musicbrainz throttled", retry_at: 20.seconds.from_now)
        end

        original.call(provider, path, **options)
      end
      expect(process(request)).to have_attributes(state: "pending", attempts: 1, due_at: 20.seconds.from_now)
      expect(recording.reload.artists.count).to eq(1)
      expect(Release.count).to eq(0)
      expect(RecordingResolution::Decision.sole).to eq(decision)
      travel 20.seconds
      expect(process(request).state).to eq("imported")
    end
  end
  it "resumes album research instead of repeating the failed recording search after cooldown" do
    observation = Scrobble.create!(user: listener, lastfm_account: listener.source_account, played_at: Time.current,
      source_fingerprint: SecureRandom.hex(32), payload: { artist_name: "Cypress Hill", album_name: "Cypress Hill", track_name: "Pigs" })
    investigation = RecordingResolution::Investigation.new(listener, observation)
    request = investigation.request
    unavailable = RecordingResolution::ProviderError.new("musicbrainz unavailable (503)", http_status: 503)
    provider_session = double(provenance: [], current_request: nil)
    run = -> { described_class.new(request, session_factory: ->(*) { provider_session }).call; request.reload }
    expect(provider_session).to receive(:get).with(:musicbrainz, "/ws/2/recording", any_args).once.and_raise(unavailable)
    expect(provider_session).to receive(:get).with(:musicbrainz, "/ws/2/release", any_args).twice do
      if request.context["recording_search_failures"].blank?
        raise RecordingResolution::ProviderError.new("musicbrainz request deferred", deferred: true, retry_at: 15.seconds.from_now)
      end

      { "data" => { "releases" => [] } }
    end

    freeze_time(with_usec: true) do
      expect(run.call).to have_attributes(state: "pending", attempts: 0)
      expect(investigation.request(refresh: true)).to eq(request)
      expect(request.context.fetch("recording_search_failures")).to include(hash_including("http_status" => 503))
      travel 17.seconds
      expect { expect(run.call.state).to eq("incomplete") }.not_to change(RecordingResolution::Decision, :count)
    end
  end

  it "resumes the retained contextual recording from assessment evidence instead of searching again" do
    title = "Blood In Your Eyes (from GTAVI: The Album)"
    observation = Scrobble.create!(user: listener, lastfm_account: listener.source_account, played_at: Time.current,
      source_fingerprint: SecureRandom.hex(32), payload: { artist_name: "Tove Lo", track_name: title, album_name: title,
        artist_mbid: "56756959-1e78-429c-b897-e1d056cb0225" })
    surface = RecordingResolution::Ledger.attach!(observation)
    claims = observation.payload.slice(*RecordingResolution::PilotRunner::CLAIM_FIELDS)
    group = RecordingResolution::Group.create!(surface_id: surface.id, version: RecordingResolution::Ledger::VERSION, claims:)
    source = JSON.parse(Rails.root.join("spec/fixtures/musicbrainz/discovery/blood-in-your-eyes.json").read)
    query = 'artist:"Tove Lo" AND recording:"Blood In Your Eyes"'
    provenance = { "provider" => "musicbrainz", "endpoint" => "/ws/2/recording", "parameters" => { "query" => query } }
    candidate = source.merge("adaptive_search" => { "strategy" => "alternate_title", "title" => source.fetch("title"), "query" => query })
    RecordingResolution::Assessment.create!(group_id: group.id, version: RecordingResolution::Assessment::INTERPRETATION_VERSION,
      actor: "catalog_workspace", digest: SecureRandom.hex(32), created_at: 3.days.ago,
      evidence: { "candidates" => [ candidate ], "requests" => [ provenance ] })
    latest = RecordingResolution::Assessment.create!(group_id: group.id, version: RecordingResolution::Assessment::INTERPRETATION_VERSION,
      actor: "catalog_workspace", digest: SecureRandom.hex(32), evidence: { "recording_search_failures" => [ { "http_status" => 503 } ] })

    recording_id = source.fetch("id")
    request = nil
    provider = double(provenance: [], current_request: { "endpoint" => "/ws/2/recording/#{recording_id}" })
    expect(provider).not_to receive(:get).with(:musicbrainz, "/ws/2/recording", any_args)
    expect(provider).to receive(:get).with(:musicbrainz, "/ws/2/recording/#{recording_id}", any_args).twice do
      raise RecordingResolution::ProviderError.new("musicbrainz unavailable (503)", http_status: 503) if request.attempts.zero?

      { "data" => source.merge("releases" => []) }
    end
    edition = JSON.parse(Rails.root.join("spec/fixtures/musicbrainz/construction/blood_in_your_eyes_editions.json").read).first
    group_id = edition.dig("release-group", "id")
    expect(provider).to receive(:get).with(:musicbrainz, "/ws/2/release", hash_including(params: hash_including(recording: recording_id)))
      .and_return("data" => { "release-count" => 1, "releases" => [ edition ] })
    expect(provider).to receive(:get).with(:musicbrainz, "/ws/2/release", hash_including(params: hash_including("release-group" => group_id)))
      .and_return("data" => { "release-count" => 1, "releases" => [ edition ] })
    expect(provider).to receive(:get).with(:musicbrainz, "/ws/2/release/#{edition['id']}", any_args) do |*_, &project|
      { "data" => project.call(edition) }
    end
    freeze_time(with_usec: true) do
      request = RecordingResolution::Investigation.new(listener, observation).request(refresh: true, reassessment: latest)
      run = -> { described_class.new(request, session_factory: ->(*) { provider }).call }
      expect(&run).not_to change(Recording, :count)
      expect(request.reload.state).to eq("pending")
      failed = RecordingResolution::Assessment.where(group_id: group.id).order(:id).last!.evidence
      expect(failed.dig("reason_details", "provider_temporarily_unavailable", "http_status")).to eq(503)
      expect(failed.fetch("candidates").pluck("id")).to include(recording_id)
      travel 6.seconds
      expect(&run).not_to change(Recording, :count)
    end
    expect(request.reload.state).to eq("imported")
    evidence = RecordingResolution::Assessment.where(group_id: group.id).order(:id).last!.evidence
    expect(evidence.dig("retained_recording_lookup", "requests")).to eq([ provenance ])
    expect(evidence.dig("recording_publications", recording_id, "verified_recording", "id")).to eq(recording_id)
    expect(evidence.dig("recording_publications", recording_id, "original_groups")).to eq([ group_id ])
    expect(CanonicalCatalog::ReviewedConstruction.for(double(evidence:), recording_id).sole.construction.base.data["id"]).to eq(edition["id"])
    expect(observation.reload.payload.fetch("track_name")).to eq(title)
  end

  it "uses only MusicBrainz for new investigations with Discogs credentials configured" do
    observation = catalog_observation(listener)
    request = RecordingResolution::Investigation.new(listener, observation).request
    allow(ENV).to receive(:values_at).and_call_original
    allow(ENV).to receive(:values_at).with("DISCOGS_CONSUMER_KEY", "DISCOGS_CONSUMER_SECRET")
      .and_return([ "FixtureKey", "FixtureSecret" ])
    allow(session).to receive(:get).and_call_original
    expect(session).not_to receive(:get).with(:discogs, any_args)

    expect { expect(process(request).state).to eq("incomplete") }.not_to change(RecordingResolution::Decision, :count)
    evidence = RecordingResolution::Ledger.assessments(listener).sole.evidence
    expect(evidence.fetch("ranking").first).to include("recording_mbid" => CatalogFixtures::IDS[:studio], "version" => RecordingResolution::Ranking::SOURCE_HINTS_VERSION)
    expect(session.provenance.pluck("provider").uniq).to eq([ "musicbrainz" ])
  end
end
