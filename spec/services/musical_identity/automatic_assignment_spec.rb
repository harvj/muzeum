require "rails_helper"

RSpec.describe MusicalIdentity::AutomaticAssignment do
  let(:artist) { Artist.create!(name: "Ensemble", mbid: SecureRandom.uuid) }
  let(:source) { { "id" => artist.mbid, "genres" => [ { "name" => "jazz-funk", "count" => 4 } ] } }
  let(:listener) { User.create!(oidc_issuer: OidcClient::ISSUER, oidc_subject: "listener") }

  it "inherits automatic Artist colors through existing credit relationships and preserves deliberate choices" do
    recording = Recording.create!(title: "Track")
    release = Release.create!(title: "Program")
    recording.recording_artists.create!(artist:, position: 1)
    release.release_artists.create!(artist:, position: 1)
    request = CatalogImport.create!(kind: described_class::KIND, entity_id: artist.id, state: "imported", due_at: Time.current)
    revision = described_class.record!(artist, request, source, provenance: {})
    again = described_class.record!(artist, request, source, provenance: {})
    expect(again.id).to eq(revision.id)
    expect(revision.evidence).to include("musicbrainz" => source)

    direct, inherited = MusicalIdentityDecision.presentation_for([ artist, recording, release ], listener:)
    expect(direct.fetch([ "Artist", artist.id ]).colors).to eq(%w[light-green blue])
    expect(inherited.values.pluck(:colors)).to eq([ %w[light-green blue], %w[light-green blue] ])

    MusicalIdentityDecision.create!(entity: artist, user: listener, personal: false, colors: [ "green" ])
    MusicalIdentityDecision.create!(entity: artist, user: listener, personal: true, colors: [ "pink" ])
    MusicalIdentityDecision.create!(entity: release, user: listener, personal: false, colors: [ "gray" ])
    described_class.record!(artist, request, source.merge("genres" => [ { "name" => "ambient", "count" => 4 } ]), provenance: {})

    direct, inherited = MusicalIdentityDecision.presentation_for([ artist, recording, release ], listener:)
    expect(direct.fetch([ "Release", release.id ]).colors).to eq([ "gray" ])
    expect(inherited.fetch([ "Recording", recording.id ]).fetch(:colors)).to eq([ "pink" ])
    expect(MusicalIdentityDecision.presentation_for([ recording ]).last.fetch([ "Recording", recording.id ]).fetch(:colors)).to eq([ "green" ])
  end

  it "reuses retained Artist metadata instead of contacting MusicBrainz" do
    retained_request = CatalogImport.create!(kind: "artist", entity_id: artist.id, state: "imported", due_at: Time.current)
    retained = CatalogRevision.create!(entity_type: "Artist", entity_id: artist.id, catalog_import: retained_request,
      evidence: { "musicbrainz" => source })
    request = CatalogImport.request!(described_class::KIND, artist.id)
    session = instance_double(RecordingResolution::ProviderSession)
    CanonicalCatalog::Processor.new(request, session_factory: ->(*) { session }).call
    expect(request.reload.state).to eq("imported")
    evidence = described_class.latest(described_class::TYPE, [ artist.id ]).fetch(artist.id).evidence
    expect(evidence).to include("source_revision_id" => retained.id, "colors" => %w[light-green blue])
  end
end
