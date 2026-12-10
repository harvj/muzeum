require "rails_helper"
require_relative "../support/site_art_pair"

RSpec.describe "Personal Resolution dashboard", type: :system do
  it "shows private metrics, five compact shares, recommendations, and the full inventory in both appearances" do
    skip "Run with BROWSER_TESTS=1 for browser conformance" unless ENV["BROWSER_TESTS"] == "1"

    driven_by :selenium, using: :headless_chrome do |options|
      options.binary = ENV["CHROME_BINARY"] if ENV["CHROME_BINARY"]
    end
    allow(SiteArt).to receive(:snapshot).and_return(SiteArtPair::SNAPSHOT)
    listener = User.create!(oidc_issuer: OidcClient::ISSUER, oidc_subject: "dashboard-browser", lastfm_username: "dashboard-browser")
    session = listener.sessions.create!(expires_at: 1.day.from_now, last_seen_at: Time.current, verified_at: Time.current,
      grant_token: "dashboard-browser-fixture")
    artist = Artist.create!(name: "The Signals")
    release = Release.create!(title: "Night Lines", catalog_verified_at: Time.current)
    %w[black brown salmon pink orange blue].each_with_index do |color, i|
      title = "Signal #{i + 1}"
      recording = Recording.create!(title:)
      recording.artists << artist
      release.catalog_track_slots.create!(title:, recording:, position: i + 1, medium: 1)
      play = listener.scrobbles.create!(played_at: (i + 1).days.ago,
        payload: { artist_name: artist.name, album_name: release.title, track_name: title })
      RecordingResolution::Ledger.record!(listener:, scrobble: play, scope: :surface, mode: "resolved", reason: "Fixture", recording:)
      MusicalIdentityDecision.create!(entity: recording, user: listener, personal: true, colors: [ color ])
    end
    3.times do |i|
      listener.scrobbles.create!(played_at: (i + 1).hours.ago,
        payload: { artist_name: artist.name, album_name: release.title, track_name: "New signal" })
    end
    snapshot = RecordingResolution::DashboardProjection.new(listener).build
    allow_any_instance_of(RecordingResolution::Dashboard).to receive(:read).and_return(snapshot)

    visit root_path
    jar = ActionDispatch::TestRequest.create.cookie_jar
    jar.signed[:session_id] = session.id
    browser = page.driver.browser
    browser.manage.add_cookie(name: "session_id", value: jar[:session_id], path: "/", http_only: true)

    [ [ 1440, 960 ], [ 390, 844 ] ].product(%w[light dark]).each do |(width, height), theme|
      browser.execute_cdp("Emulation.setDeviceMetricsOverride", width:, height:, deviceScaleFactor: 1, mobile: width < 700)
      browser.execute_cdp("Emulation.setEmulatedMedia", features: [
        { name: "prefers-color-scheme", value: theme }, { name: "prefers-reduced-motion", value: "reduce" }
      ])
      visit resolution_surfaces_path
      expect(page).to have_css("progress[value='6'][max='7']")
      expect(page).to have_css(".resolution-dashboard-colors li", count: 5)
      expect(page).to have_text("3 Plays awaiting resolution")
      row = find(".resolution-recommendation", text: "New signal")
      expect(row).to have_text("The Signals · Night Lines")
      expect(row).to have_text("3 Plays awaiting resolution")
      expect(row).to have_no_css("a")
      expect(page.evaluate_script("getComputedStyle(document.querySelector('progress')).height")).to eq("20px")
      expect(page.evaluate_script("getComputedStyle(document.querySelector('.resolution-recommendation')).cursor")).to eq("pointer")
      expect(page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")).to be(true)
      page.execute_script("arguments[0].focus()", row.native)
      expect(page.evaluate_script("getComputedStyle(document.activeElement).outlineStyle")).to eq("solid")
      if ENV["PERSONAL_DASHBOARD_CAPTURES"]
        capture(browser, width < 700 ? "mobile" : "desktop", theme)
      end
    end

    ratio = page.evaluate_script(<<~JS)
      (() => {
        const meter = document.querySelector(".resolution-dashboard progress");
        meter.value = 1;
        meter.max = 58472;
        return meter.position;
      })()
    JS
    expect(ratio).to be_within(1e-12).of(1.0 / 58_472)

    row = find(".resolution-recommendation", text: "New signal")
    target = row[:href]
    row.find("p").click
    expect(page).to have_current_path(target)
    visit resolution_surfaces_path
    click_link "View all surfaces"
    expect(page).to have_text("Surface inventory")
    expect(page).to have_link("Signal 1")
    click_link "Unresolved"
    expect(page).to have_link("New signal")
    expect(page).to have_no_link("Signal 1")
  ensure
    browser&.execute_cdp("Emulation.clearDeviceMetricsOverride")
    browser&.execute_cdp("Emulation.setEmulatedMedia", features: [])
  end

  def capture(browser, size, theme)
    page.evaluate_async_script("const done = arguments[0]; document.fonts.ready.then(() => requestAnimationFrame(() => done(true)))")
    dimensions = browser.execute_cdp("Page.getLayoutMetrics").fetch("cssContentSize")
    clip = dimensions.slice("x", "y", "width", "height").merge("scale" => 1)
    screenshot = browser.execute_cdp("Page.captureScreenshot", format: "png", captureBeyondViewport: true, clip:)
    File.binwrite(File.join(ENV.fetch("PERSONAL_DASHBOARD_CAPTURES"), "#{size}-#{theme}.png"), Base64.decode64(screenshot.fetch("data")))
  end
end
