require "rails_helper"
require_relative "../support/site_art_pair"

RSpec.describe "Guide category interaction states", type: :system do
  it "keeps foreground and focus visible in light and dark appearances" do
    skip "Run with BROWSER_TESTS=1 for browser conformance" unless ENV["BROWSER_TESTS"] == "1"

    driven_by :selenium, using: :headless_chrome do |options|
      options.binary = ENV["CHROME_BINARY"] if ENV["CHROME_BINARY"]
    end
    allow(SiteArt).to receive(:snapshot).and_return(SiteArtPair::SNAPSHOT)
    browser = page.driver.browser
    %w[light dark].each do |theme|
      browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: theme } ])
      visit guide_path(category: "knowledge")
      expect(page).to have_css('.guide-filters [aria-current="page"]', text: "Musical knowledge")
      doc_id = browser.execute_cdp("DOM.getDocument").dig("root", "nodeId")
      browser.execute_cdp("DOM.enable")
      browser.execute_cdp("CSS.enable")
      [ '.guide-filters a:not([aria-current])', '.guide-filters [aria-current]' ].each do |selector|
        node = browser.execute_cdp("DOM.querySelector", nodeId: doc_id, selector:).fetch("nodeId")
        [ [], [ "hover" ], [ "focus", "focus-visible" ] ].each do |states|
          browser.execute_cdp("CSS.forcePseudoState", nodeId: node, forcedPseudoClasses: states)
          color, ink, outline = page.evaluate_script(<<~JS, selector)
            (() => {
              const link = getComputedStyle(document.querySelector(arguments[0]));
              const root = getComputedStyle(document.documentElement);
              const probe = document.createElement("i");
              probe.style.color = root.getPropertyValue("--ink").trim();
              document.body.append(probe);
              const ink = getComputedStyle(probe).color;
              probe.remove();
              return [link.color, ink, link.outlineStyle];
            })()
          JS
          expect(color).to eq(ink)
          expect(outline).to eq("solid") if states.include?("focus-visible")
        end
        browser.execute_cdp("CSS.forcePseudoState", nodeId: node, forcedPseudoClasses: []) if selector.include?(":not")
      end
      if ENV["MUZEUM_RC2_SCREENSHOTS"]
        page.save_screenshot(File.join(ENV.fetch("MUZEUM_RC2_SCREENSHOTS"), "guide-navigation-#{theme}.png"))
      end
    end
  end
end
