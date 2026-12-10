require "rails_helper"

RSpec.describe "Provisional colors in the Guide", type: :system do
  before do
    skip "Run with BROWSER_TESTS=1 for browser conformance" unless ENV["BROWSER_TESTS"] == "1"

    driven_by :selenium, using: :headless_chrome do |options|
      options.binary = ENV["CHROME_BINARY"] if ENV["CHROME_BINARY"]
    end
  end

  it "opens supporting evidence from the Artist detail and shows the confirmed palette" do
    curator = User.create!(oidc_issuer: OidcClient::ISSUER, oidc_subject: "guide-curator")
    account = LastfmAccount.associate!(curator, "guide-curator")
    ListeningProfile.establish!(account:, owner: curator, reference: "Guide browser fixture")
    session = curator.sessions.create!(expires_at: 1.day.from_now, last_seen_at: Time.current,
      verified_at: Time.current, grant_token: "guide-curator-fixture")
    artist = Artist.create!(name: "Harbor Jazz Ensemble", mbid: SecureRandom.uuid)
    work = CatalogImport.create!(kind: MusicalIdentity::Provisional::KIND, entity_id: artist.id,
      state: "imported", due_at: Time.current)
    source = { "id" => artist.mbid, "genres" => [ { "name" => "jazz-funk", "count" => 4 } ] }
    MusicalIdentity::Provisional.record!(artist, work, source, provenance: {})

    visit root_path
    jar = ActionDispatch::TestRequest.create.cookie_jar
    jar.signed[:session_id] = session.id
    browser = page.driver.browser
    browser.manage.add_cookie(name: "session_id", value: jar[:session_id], path: "/", http_only: true)

    [ [ 1440, 960, "light" ], [ 390, 844, "dark" ] ].each do |width, height, theme|
      browser.execute_cdp("Emulation.setDeviceMetricsOverride", width:, height:, deviceScaleFactor: 1, mobile: width < 700)
      browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: theme } ])
      visit artist_path(artist)
      find("a.identity-badge[href='#guide-assignment']", match: :first).click
      within("dialog[open]") do
        expect(page).to have_text("Provisional shared assignment")
        find("summary", text: "MusicBrainz evidence and interpretation").click
        expect(page).to have_text("jazz-funk · 4 votes")
        expect(page).to have_button("Confirm provisional colors")
      end
      if ENV["MUZEUM_GUIDE_SCREENSHOTS"].present?
        browser.execute_async_script(<<~JS)
          const done = arguments[0]
          Promise.allSettled(document.querySelector("dialog[open]").getAnimations().map(animation => animation.finished)).then(done)
        JS
        page.save_screenshot(File.join(ENV.fetch("MUZEUM_GUIDE_SCREENSHOTS"), "guide-#{theme}.png"))
      end
    end

    within("dialog[open]") { click_button "Confirm provisional colors" }
    Selenium::WebDriver::Wait.new(timeout: Capybara.default_max_wait_time).until do
      page.evaluate_script(<<~JS)
        document.querySelector("dialog[open] .identity-assignment-summary")?.textContent.includes("Confirmed shared assignment")
      JS
    end
    expect(MusicalIdentityDecision.sole.colors).to eq(%w[light-green blue])
  end
end
