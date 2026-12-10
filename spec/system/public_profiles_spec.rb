require "rails_helper"
require_relative "../support/site_art_pair"
require_relative "../support/public_profile_fixture"

RSpec.describe "Public profile browsing", type: :system do
  include PublicProfileFixture

  before do
    allow(SiteArt).to receive(:snapshot).and_return(SiteArtPair::SNAPSHOT)
    skip "Run with BROWSER_TESTS=1 for public profile browser verification" unless ENV["BROWSER_TESTS"] == "1"

    driven_by :selenium, using: :headless_chrome do |options|
      options.binary = ENV["CHROME_BINARY"] if ENV["CHROME_BINARY"]
    end
  end

  it "keeps both anonymous entry points usable across desktop light and mobile dark modes" do
    fixture = listening_profile_fixture
    authorize_fixture_publication(fixture)
    browser = page.driver.browser
    allow(PublicCatalogSnapshot).to receive(:read).and_return(PublicCatalogSnapshot.build)

    [ [ 1440, 960 ], [ 390, 844 ] ].product(%w[light dark]).each do |(width, height), theme|
      browser.execute_cdp("Emulation.setDeviceMetricsOverride", width:, height:, deviceScaleFactor: 1, mobile: width < 700)
      browser.execute_cdp("Emulation.setEmulatedMedia", features: [
        { name: "prefers-color-scheme", value: theme }, { name: "prefers-reduced-motion", value: "reduce" }
      ])
      visit root_path
      expect(page).to have_css("main h1", exact_text: "An independent archive of music and listening.")
      expect(page).to have_css("progress[value='1'][max='2']")
      expect(page).to have_text("Heavy · Intense · Relentless")
      expect(page).to have_no_button("Request Access")
      expect(page).to have_no_link("Open your archive")
      expect(page).to have_no_select("Appearance")
      trigger = find(".shell-appearance summary[aria-label='Appearance settings']")
      expect(page.evaluate_script(<<~JS)).to be(true)
        (() => {
          const icon = document.querySelector(".shell-appearance summary").getBoundingClientRect()
          const { clientWidth, clientHeight } = document.documentElement
          const right = clientWidth - icon.right
          const bottom = clientHeight - icon.bottom
          return right >= 0 && right < 24 && bottom >= 0 && bottom < 24
        })()
      JS
      trigger.send_keys(:enter)
      expect(page).to have_select("Appearance")
      expect(page).to have_no_button("Pause light")
      trigger.send_keys(:enter)
      expect(page).to have_no_select("Appearance")
      verify_navigation
      verify_viewport(width, theme)
      capture("landing-#{theme}")

      visit public_profile_path(fixture.fetch(:profile))
      expect(page).to have_content("Unresolved")
      expect(page).to have_no_link("Resolution")
      verify_navigation
      verify_viewport(width, theme)
      capture("archive-#{theme}")

      click_link "Harbor Lights"
      expect(page).to have_content("1 resolved listening observation")
      click_link "Harbor Sessions"
      expect(page).to have_content("The Empty Pier")
      expect(page).to have_no_button("Import")
      verify_navigation
      verify_viewport(width, theme)
    end
  ensure
    browser&.execute_cdp("Emulation.clearDeviceMetricsOverride")
    browser&.execute_cdp("Emulation.setEmulatedMedia", features: [])
  end

  def verify_navigation
    expect(page).to have_css('header .harvj-wordmark[href="https://muzeum.fm/"]')
    expect(page).to have_link("Jim Harvey", href: "https://harvj.com/")
    expect(page).to have_link("Log In", href: login_path)
    expect(page).to have_no_css("header .harvj-session > summary")
  end

  def verify_viewport(width, theme)
    texture = theme == "light" ? "limestone" : "onyx"
    expect(page).to have_css("img.site-art-background[src$='#{texture}.jpg']", visible: :all)
    expect(page.evaluate_script("innerWidth")).to eq(width)
    expect(page.evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth")).to be(true)
  end

  def capture(name)
    return unless ENV["PUBLIC_PROFILE_CAPTURES"]

    page.evaluate_async_script("const done = arguments[0]; document.fonts.ready.then(() => requestAnimationFrame(() => done(true)))")
    page.save_screenshot(File.join(ENV.fetch("PUBLIC_PROFILE_CAPTURES"), "#{name}.png"))
  end
end
