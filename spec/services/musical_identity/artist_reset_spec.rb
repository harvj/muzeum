require "rails_helper"

RSpec.describe MusicalIdentity::ArtistReset do
  let(:listener) { User.create!(oidc_issuer: OidcClient::ISSUER, oidc_subject: "reset-listener") }
  let(:artist) { Artist.create!(name: "Ensemble", mbid: SecureRandom.uuid) }
  let(:source) { { "id" => artist.mbid, "genres" => [ { "name" => "jazz-funk", "count" => 1 } ] } }
  let(:policy) { MusicalIdentity::AutomaticAssignment }

  def retain(artist, source)
    import = CatalogImport.create!(kind: "artist", entity_id: artist.id, state: "imported", due_at: Time.current)
    CatalogRevision.create!(entity_type: "Artist", entity_id: artist.id, catalog_import: import, evidence: { "musicbrainz" => source })
  end

  def palette(entity, viewer: nil)
    direct, inherited = MusicalIdentityDecision.presentation_for([ entity ], listener: viewer)
    key = [ entity.class.name, entity.id ]
    direct[key]&.effective_colors || inherited.dig(key, :colors) || []
  end

  it "replaces deliberate shared colors and neutral decisions, preserves personal and descendant decisions, and appends reversals" do
    retain(artist, source)
    original = MusicalIdentityDecision.create!(entity: artist, user: listener, colors: [ "brown" ])
    personal = MusicalIdentityDecision.create!(entity: artist, user: listener, personal: true, colors: [ "pink" ])
    with_no_identity = Artist.create!(name: "Unassociated")
    prior_unassociated = MusicalIdentityDecision.create!(entity: with_no_identity, user: listener, colors: [ "black" ])
    release = Release.create!(title: "Album")
    release.release_artists.create!(artist:, position: 1)
    track = Recording.create!(title: "Track")
    track.recording_artists.create!(artist:, position: 1)
    direct = MusicalIdentityDecision.create!(entity: track, user: listener, colors: [ "gray" ])

    expect(described_class.apply!(with_no_identity.id)).to include("evaluated" => 2, "shared_decisions_replaced" => 2,
      "two_colors" => 1, "neutral_by_reason" => { "no_musicbrainz_artist" => 1 },
      "inherited_palettes_changed" => { "Release" => 1, "Recording" => 0 })
    revision = described_class.active([ artist.id ]).fetch(artist.id)
    expect(revision.evidence).to include("superseded_shared_decision_id" => original.id, "musicbrainz" => source)
    expect(palette(artist)).to eq(%w[light-green blue])
    expect(palette(artist, viewer: listener)).to eq([ "pink" ])
    expect(palette(release)).to eq(%w[light-green blue])
    expect(palette(track)).to eq([ "gray" ])
    expect(palette(with_no_identity)).to eq([])
    expect { described_class.apply!(with_no_identity.id) }.to raise_error(ArgumentError, /already recorded/)

    later = MusicalIdentityDecision.create!(entity: artist, user: listener, colors: [])
    expect(policy.deliberate?(artist)).to be(true)
    expect(palette(artist)).to eq([])
    expect(described_class.revert!).to eq(2)
    expect(palette(with_no_identity)).to eq([ "black" ])
    expect(palette(artist)).to eq([])
    expect(MusicalIdentityDecision.order(:id)).to eq([ original, personal, prior_unassociated, direct, later ])
    expect(described_class.revert!).to eq(0)
  end

  it "requires every linked Artist to have an acquisition outcome before modifying any shared palettes" do
    retain(artist, source)
    missing = Artist.create!(name: "Missing", mbid: SecureRandom.uuid)
    expect { described_class.apply!(missing.id) }.to raise_error(ArgumentError, /Metadata is pending/)
    expect(CatalogRevision.where(entity_type: described_class::TYPE)).to be_empty
  end

  it "acquires metadata through the catalog worker without replacing a deliberate shared decision" do
    manual = MusicalIdentityDecision.create!(entity: artist, user: listener, colors: [])
    request = CatalogImport.request!(policy::ACQUISITION_KIND, artist.id, "mbid" => artist.mbid)
    client = instance_double(Clients::Musicbrainz)
    session = instance_double(RecordingResolution::ProviderSession, provenance: [])
    allow(client).to receive(:catalog_artist).with(session, artist.mbid, with_status: true)
      .and_return("status" => 200, "data" => source)
    allow(Clients::Musicbrainz).to receive(:new).and_return(client)
    CanonicalCatalog::Processor.new(request, session_factory: ->(*) { session }).call
    expect(request.reload.state).to eq("imported")
    expect(palette(artist)).to eq([])
    described_class.apply!(artist.id)
    expect(policy.deliberate?(artist)).to be(false)
    expect(palette(artist)).to eq(%w[light-green blue])
    expect(MusicalIdentityDecision.find(manual.id).colors).to eq([])
  end
end
