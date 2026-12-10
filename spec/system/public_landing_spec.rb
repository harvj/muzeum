require "rails_helper"
require_relative "../support/site_art_pair"

RSpec.describe "Public landing", type: :system do
  it "shows a responsive snapshot in the shared shell in both appearances" do
    skip "Run with BROWSER_TESTS=1 for browser conformance" unless ENV["BROWSER_TESTS"] == "1"

    driven_by :selenium, using: :headless_chrome do |options|
      options.binary = ENV["CHROME_BINARY"] if ENV["CHROME_BINARY"]
    end
    allow(SiteArt).to receive(:snapshot).and_return(SiteArtPair::SNAPSHOT)
    snapshot = if ENV["PUBLIC_LANDING_SNAPSHOT"]
      JSON.parse(File.read(ENV.fetch("PUBLIC_LANDING_SNAPSHOT")))
    else
      PublicCatalogSnapshot.build
    end
    allow(PublicCatalogSnapshot).to receive(:read).and_return(snapshot)
    browser = page.driver.browser

    [ [ 1440, 1024 ], [ 390, 844 ] ].product(%w[light dark]).each do |(width, height), theme|
      browser.execute_cdp("Emulation.setDeviceMetricsOverride", width:, height:, deviceScaleFactor: 1, mobile: width < 700)
      browser.execute_cdp("Emulation.setEmulatedMedia", features: [
        { name: "prefers-color-scheme", value: theme }, { name: "prefers-reduced-motion", value: "reduce" }
      ])
      visit root_path
      expect(page).to have_link("Log In", href: login_path)
      expect(page).to have_css("main progress")
      expect(page).to have_css(".public-landing-legend li", count: 13)
      expect(page).to have_text("Heavy · Intense · Relentless")
      expect(page).to have_no_button("Request Access")
      expect(page).to have_no_link("qalephd")
      expect(page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")).to be(true)
      expect(page.evaluate_script("getComputedStyle(document.querySelector('.public-landing-swatch')).backgroundColor")).not_to eq("rgba(0, 0, 0, 0)")
      capture(browser, width < 700 ? "mobile" : "desktop", theme)
    end
  ensure
    browser&.execute_cdp("Emulation.clearDeviceMetricsOverride")
    browser&.execute_cdp("Emulation.setEmulatedMedia", features: [])
  end

  def capture(browser, size, theme)
    return unless ENV["PUBLIC_LANDING_CAPTURES"]

    page.evaluate_async_script("const done = arguments[0]; document.fonts.ready.then(() => requestAnimationFrame(() => done(true)))")
    dimensions = browser.execute_cdp("Page.getLayoutMetrics").fetch("cssContentSize")
    clip = dimensions.slice("x", "y", "width", "height").merge("scale" => 1)
    screenshot = browser.execute_cdp("Page.captureScreenshot", format: "png", captureBeyondViewport: true, clip:)
    File.binwrite(File.join(ENV.fetch("PUBLIC_LANDING_CAPTURES"), "#{size}-#{theme}.png"), Base64.decode64(screenshot.fetch("data")))
  end
end
