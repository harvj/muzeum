require "rails_helper"
require_relative "../support/site_art_pair"

RSpec.describe "The Muzeum Guide and personal editor", type: :system do
  it "opens direct Guide links, preserves context, and keeps neutral and reset decisions private" do
    skip "Run with BROWSER_TESTS=1 for browser conformance" unless ENV["BROWSER_TESTS"] == "1"
    driven_by :selenium, using: :headless_chrome do |options|
      options.binary = ENV["CHROME_BINARY"] if ENV["CHROME_BINARY"]
    end
    allow(SiteArt).to receive(:snapshot).and_return(SiteArtPair::SNAPSHOT)
    listener, other = %w[guide-folio guide-other].map do |name|
      User.create!(oidc_issuer: OidcClient::ISSUER, oidc_subject: name, lastfm_username: name)
    end
    artist = Artist.create!(name: "The Night Shelf", mbid: SecureRandom.uuid)
    recording = Recording.create!(title: "A Quiet Turn", mbid: SecureRandom.uuid)
    recording.artists << artist
    shared = MusicalIdentityDecision.create!(entity: artist, user: other, colors: %w[beige yellow])
    [ listener, other ].each do |user|
      play = user.scrobbles.create!(played_at: Time.current,
        payload: { artist_name: artist.name, album_name: "Night", track_name: recording.title })
      RecordingResolution::Ledger.record!(listener: user, scrobble: play, scope: :surface, mode: "resolved",
        reason: "Guide fixture", recording:)
    end

    visit root_path
    click_link "Guide", exact: true
    fill_in "Search the Guide", with: "first supported publication"
    click_button "Search"
    expect(page).to have_css("details#original-publication")
    click_link "Musical knowledge", exact: true
    expect(page).to have_css("nav [aria-current=page]", text: "Musical knowledge")

    [ [ 1440, 960 ], [ 390, 844 ] ].product(%w[light dark]).each do |(width, height), theme|
      browser = page.driver.browser
      browser.execute_cdp("Emulation.setDeviceMetricsOverride", width:, height:, deviceScaleFactor: 1, mobile: width < 700)
      browser.execute_cdp("Emulation.setEmulatedMedia", features: [
        { name: "prefers-color-scheme", value: theme }, { name: "prefers-reduced-motion", value: "reduce" }
      ])
      size = width < 700 ? "mobile" : "desktop"
      visit guide_path
      expect(page).to have_text("Your digital music shelf")
      capture("guide", size, theme)
      visit guide_path(anchor: "musical-identity-colors")
      expect(page).to have_css("#musical-identity-colors[open] .guide-palette .identity-swatch", count: 12)
      expect(page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")).to be(true)
      expect(page.evaluate_script('getComputedStyle(document.querySelector(".guide-palette .identity-light-green")).backgroundColor'))
        .to eq("rgb(162, 217, 206)")
      visit guide_path(anchor: "recording-versions")
      expect(page).to have_css("#recording-versions[open]")
      within("#recording-versions") { click_link "Song", exact: true }
      expect(page).to have_css("#song[open]")
      authenticate(listener)
      visit recording_path(recording)
      expect(page).to have_css("form[action='#{chronology_recording_path(recording)}']", visible: :all)
      find_link("About this recording").click
      within("dialog.guide-context[open]") do
        expect(page).to have_text("A Recording is a distinct recorded realization")
        click_link "Song", exact: true
        expect(page).to have_text("A Song identifies a musical work")
        capture("context", size, theme)
      end
      page.driver.browser.action.send_keys(:escape).perform
      expect(page).to have_css(".catalog-heading a:focus", text: "About this recording")
      expect(page).to have_current_path(recording_path(recording))
      find(".catalog-heading .identity-badge").click
      within("dialog.musical-identity-dialog[open]") do
        expect(page).to have_text("Inherited from The Night Shelf")
        expect(page).to have_no_button("Save shared colors")
        expect(page).to have_no_link("Edit shared musical identity")
        expect(page.evaluate_script(<<~JS)).to be(true)
          [...document.querySelectorAll(".identity-choice input:checked")].every(input => {
            const swatch = input.nextElementSibling.getBoundingClientRect();
            const order = input.nextElementSibling.nextElementSibling.getBoundingClientRect();
            return Math.abs((swatch.top + swatch.bottom) - (order.top + order.bottom)) < 1
              && Math.abs((swatch.left + swatch.right) - (order.left + order.right)) < 1;
          })
        JS
        capture("identity", size, theme)
        click_button "Cancel"
      end
      page.driver.browser.manage.delete_cookie("session_id")
    end

    authenticate(listener)
    visit recording_path(recording)
    find(".catalog-heading .identity-badge").click
    within("dialog.musical-identity-dialog[open]") { click_button "Clear colors" }
    expect(page).to have_no_css("dialog[open]")
    expect(page).to have_css(".catalog-heading .identity-badge:not([data-identity-first])")
    neutral = MusicalIdentityDecision.where(entity: recording).sole
    expect(neutral).to have_attributes(user: listener, personal: true, neutral: true, colors: [])
    expect(RecordingResolution::DashboardProjection.new(listener).build.fetch("character")).to include("neutral" => 2, "beige" => 0)
    expect(RecordingResolution::DashboardProjection.new(other).build.fetch("character")).to include("neutral" => 0, "beige" => 1)
    authenticate(other)
    visit recording_path(recording)
    expect(page).to have_css(".catalog-heading .identity-badge[data-identity-first='beige']")
    authenticate(listener)
    visit recording_path(recording)
    find(".catalog-heading .identity-badge").click
    within("dialog.musical-identity-dialog[open]") do
      expect(page).to have_text("Deliberately neutral")
      page.evaluate_async_script(<<~JS)
        const done = arguments[0];
        document.addEventListener("turbo:morph", () => done(), { once: true });
        window.Turbo.session.refresh(document.baseURI, { method: "morph", scroll: "preserve" });
      JS
      expect(page).to have_text("Deliberately neutral")
      click_button "Reset to default"
    end
    expect(page).to have_css(".catalog-heading .identity-badge[data-identity-first='beige']")
    expect(RecordingResolution::DashboardProjection.new(listener).build.fetch("character")).to include("neutral" => 0, "beige" => 1)
    expect(neutral.reload).to be_neutral
    expect(shared.reload.colors).to eq(%w[beige yellow])
    expect(MusicalIdentityDecision.where(entity: recording).order(:id).pluck(:neutral)).to eq([ true, nil ])
  end

  def authenticate(user)
    session = user.sessions.create!(expires_at: 1.day.from_now, last_seen_at: Time.current,
      verified_at: Time.current, grant_token: SecureRandom.hex)
    jar = ActionDispatch::TestRequest.create.cookie_jar
    jar.signed[:session_id] = session.id
    page.driver.browser.manage.add_cookie(name: "session_id", value: jar[:session_id], path: "/", http_only: true)
  end

  def capture(context, size, theme)
    directory = ENV["MUZEUM_GUIDE_SCREENSHOTS"]
    return if directory.blank?

    page.evaluate_async_script("const done = arguments[0]; document.fonts.ready.then(() => requestAnimationFrame(() => done(true)))")
    page.save_screenshot(File.join(directory, "#{context}-#{size}-#{theme}.png"))
  end
end
