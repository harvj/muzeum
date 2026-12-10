require "rails_helper"

RSpec.describe "Automatic colors and the independent identity editor", type: :system do
  before do
    skip "Run with BROWSER_TESTS=1 for browser conformance" unless ENV["BROWSER_TESTS"] == "1"

    driven_by :selenium, using: :headless_chrome do |options|
      options.binary = ENV["CHROME_BINARY"] if ENV["CHROME_BINARY"]
    end
  end

  it "uses the same shared controls for automatic colors and deliberate edits" do
    curator = User.create!(oidc_issuer: OidcClient::ISSUER, oidc_subject: "guide-curator")
    account = LastfmAccount.associate!(curator, "guide-curator")
    ListeningProfile.establish!(account:, owner: curator, reference: "Guide browser fixture")
    session = curator.sessions.create!(expires_at: 1.day.from_now, last_seen_at: Time.current,
      verified_at: Time.current, grant_token: "guide-curator-fixture")
    artist = Artist.create!(name: "Harbor Jazz Ensemble", mbid: SecureRandom.uuid)
    work = CatalogImport.create!(kind: MusicalIdentity::AutomaticAssignment::KIND, entity_id: artist.id,
      state: "imported", due_at: Time.current)
    source = { "id" => artist.mbid, "genres" => [ { "name" => "jazz-funk", "count" => 4 } ] }
    MusicalIdentity::AutomaticAssignment.record!(artist, work, source, provenance: {})

    visit root_path
    jar = ActionDispatch::TestRequest.create.cookie_jar
    jar.signed[:session_id] = session.id
    browser = page.driver.browser
    browser.manage.add_cookie(name: "session_id", value: jar[:session_id], path: "/", http_only: true)

    visit artist_path(artist)
    find(".catalog-heading .identity-badge").click
    within("dialog.musical-identity-dialog[open]") do
      expect(page).to have_text("Assigned using MusicBrainz evidence")
      expect(page).to have_no_button("Save shared colors")
      click_button "Close"
    end

    click_link "Edit shared musical identity"
    expect(page).to have_css("#identity-color-blue:checked", visible: :all)
    find("label:has(#identity-color-blue)").click
    click_button "Save shared colors"
    expect(page).to have_current_path(artist_path(artist))
    expect(MusicalIdentityDecision.sole.colors).to eq([ "light-green" ])
  end
end
