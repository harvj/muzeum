require "rails_helper"
require_relative "../support/oidc_flow"

RSpec.describe "Surface attribution to an existing recording", type: :request do
  include OidcFlow
  before { prepare_oidc }
  after { restore_oidc }

  it "attributes the reported Dream Girl plays without changing catalog identities or admissions" do
    finish_oidc
    listener = User.find_by!(oidc_subject: @subject)
    account = LastfmAccount.associate!(listener, "existing-recording-attribution")
    credit = [ { "name" => "Desire", "artist" => { "id" => SecureRandom.uuid, "name" => "Desire" } } ]
    single, album, provider = Array.new(3) do
      { "id" => SecureRandom.uuid, "title" => "Human Nature", "length" => 225_000, "artist-credit" => credit }
    end
    [ [ single, "Dangerous Drug", "Single mix" ], [ album, "Games People Play", "Album mix" ] ].each do |row, title, description|
      recording = Recording.create!(title: row["title"], mbid: row["id"], duration_ms: row["length"])
      artist = Artist.find_or_create_by!(mbid: credit.first.dig("artist", "id")) { |entry| entry.name = "Desire" }
      RecordingArtist.create!(recording:, artist:, position: 1)
      Release.create!(title:, catalog_verified_at: Time.current).catalog_track_slots.create!(recording:, medium: 1,
        position: 1, title: recording.title, track_mbid: SecureRandom.uuid)
      RecordingDescriptionDecision.record!(user: listener, recording:, description:, expected: nil)
    end
    date = Time.current.change(usec: 0)
    plays = 12.times.map do |i|
      Scrobble.create!(user: listener, lastfm_account: account, played_at: date - i.minutes,
        payload: { artist_name: "Desire", album_name: "Dream Girl", track_name: "Human Nature" })
    end
    surface = RecordingResolution::Ledger.attach!(plays.first)
    group = RecordingResolution::Group.create!(surface_id: surface.id, claims: {}, version: RecordingResolution::Ledger::VERSION)
    edition = { "id" => SecureRandom.uuid, "title" => "Dream Girl", "date" => "2025-02-28", "status" => "Official",
      "artist-credit" => credit, "release-group" => { "id" => SecureRandom.uuid, "title" => "Dream Girl",
        "primary-type" => "Album", "first-release-date" => "2025-02-28" },
      "media" => [ { "position" => 1, "track-count" => 1, "tracks" => [
        { "id" => SecureRandom.uuid, "position" => 1, "title" => "Human Nature", "recording" => provider }
      ] } ] }
    RecordingResolution::Assessment.create!(group_id: group.id, version: RecordingResolution::Assessment::INTERPRETATION_VERSION,
      actor: "fixture", digest: SecureRandom.hex(32), evidence: { "candidates" => [ provider, single, album ], "construction_editions" => [ edition ] })

    get archive_path(q: "Human Nature", resolution: "unresolved")
    link = Nokogiri::HTML(response.body).at_css("a[data-plays-review][href^='/resolution/#{plays.first.id}?']")
    get link["href"]
    section = Nokogiri::HTML(response.body).at_css('section[aria-label="Attribute plays to an existing recording"]')
    expect(section.text).to include("Dangerous Drug", "Single mix", "Games People Play", "Album mix")
    get section.css("a").find { |choice| choice.text.include?("Dangerous Drug") }["href"]
    preview = Nokogiri::HTML(response.body)
    direct = 'section[aria-label="Attribute plays to an existing recording"]'
    expect(preview.css("#{direct} li.resolution-option").size).to eq(2)
    expect(preview.css("a.resolution-choice[aria-current]").map(&:text).join).to include("Dangerous Drug", "Desire", "3:45", "Selected")
    head_count = RecordingResolution::Decision.count
    get preview.at_css("#{direct} a[aria-current]")["href"]
    cleared = Nokogiri::HTML(response.body)
    expect(cleared.at_css("#{direct} a[aria-current], form[action*='/attribute_surface']")).to be_nil
    get cleared.css("#{direct} a").find { |choice| choice.text.include?("Games People Play") }["href"]
    switched = Nokogiri::HTML(response.body)
    expect(switched.at_css("a.resolution-choice[aria-current]").text).to include("Games People Play")
    get switched.at_css("a.resolution-choice[href*='candidate=#{provider.fetch('id')}']")["href"]
    investigation = Nokogiri::HTML(response.body)
    expect(investigation.at_css("#{direct} a[aria-current], form[action*='/attribute_surface']")).to be_nil
    expect(investigation.at_css("a.resolution-choice[aria-current]")["href"]).to include(provider.fetch("id"))
    expect(RecordingResolution::Decision.count).to eq(head_count)
    get investigation.css("#{direct} a").find { |choice| choice.text.include?("Dangerous Drug") }["href"]
    preview = Nokogiri::HTML(response.body)
    expect(preview.text).to include("Attribute 12 matching plays")
    expect(preview.text).not_to include("Admit 1 new release", "Confirm recording equivalence")
    form = preview.at_css('form[action*="/attribute_surface"]')
    fields = form.css('input[type="hidden"]').to_h { |input| [ input["name"], input["value"] ] }
    counts = -> { [ Recording.count, Release.count, RecordingSourceDecision.count, RecordingReconciliation.count, SongRecordingDecision.count, CatalogImport.count ] }
    expect { post form["action"], params: fields }.not_to change(&counts)
    expect(URI.parse(response.location).path).to eq(archive_path)
    expect(response.location).to include("q=Human+Nature")
    recording = Recording.find_by!(mbid: single.fetch("id"))
    expect(RecordingResolution::Ledger.effective(listener).where(id: plays.map(&:id)).map(&:effective_recording_id).uniq).to eq([ recording.id ])
    expect(plays.map { |play| play.reload.payload["album_name"] }.uniq).to eq([ "Dream Girl" ])
    expect { post form["action"], params: fields }.not_to change(RecordingResolution::Decision, :count)
  end
end
