require "rails_helper"
require_relative "../support/oidc_flow"
require_relative "../support/narrow_stairs_fixture"

RSpec.describe "Resolution dashboard return", type: :request do
  include OidcFlow
  include NarrowStairsFixture

  around do |example|
    original = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    example.run
  ensure
    Rails.cache = original
  end

  before { prepare_oidc }
  after { restore_oidc }

  %w[dashboard inventory direct].each do |source|
    it "returns to the #{source} context and keeps other navigation available" do
      finish_oidc
      user = User.find_by!(oidc_subject: @subject)
      LastfmAccount.associate!(user, "resolution-return-#{source}")
      observation, assessment = narrow_stairs_assessment(user)
      dashboard = RecordingResolution::Dashboard.new(user)
      dashboard.refresh!
      inventory = resolution_surfaces_path(view: "all", filter: "unresolved")

      if source == "direct"
        get resolution_surface_path(observation, resolution_review: "invalid")
      else
        get(source == "dashboard" ? resolution_surfaces_path : inventory)
        page = Nokogiri::HTML(response.body)
        selector = source == "dashboard" ? ".resolution-recommendation" : ".resolution-inventory tbody th a"
        expect(page.at_css('.library-nav [aria-current="page"]')&.text).to eq("Resolution") if source == "dashboard"
        get page.at_css(selector)["href"]
      end

      page = Nokogiri::HTML(response.body)
      expect(page.at_css(%q(.library-nav a[href="/resolution"]))&.[]("aria-current")).to be_nil
      submit = page.css("form").find { |form| form["action"]&.include?("/decide") && form.at_css('[name="construct_release"]') }
      post submit["action"], params: { scope: "surface", recording_mbid: NarrowStairsFixture::RECORDING,
        assessment_id: assessment.id, construct_release: NarrowStairsFixture::ORIGINAL }
      expect(flash[:notice]).to eq("Recording decision saved.")
      expect(response).to redirect_to({ "dashboard" => resolution_surfaces_path, "inventory" => inventory,
        "direct" => resolution_surface_path(observation) }.fetch(source))
      get resolution_surfaces_path
      expect(Nokogiri::HTML(response.body).at_css(".resolution-recommendation")).to be_nil
    end
  end
end
