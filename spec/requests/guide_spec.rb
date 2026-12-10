require "rails_helper"

RSpec.describe "Guide", type: :request do
  it "serves and searches general concepts without signing in" do
    get guide_path
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Your digital music shelf", 'id="recording-versions"')
    expect(response.body).not_to include('id="identity-color-black"')

    get guide_path, params: { q: "distinct events", category: "listening" }
    expect(response.body).to include('id="play"')
    expect(response.body).not_to include('id="canonical-identity"')

    get guide_concept_path("reset-to-default")
    expect(response.body).to include("Reset to default", "/guide#personal-overrides", "Open in the Guide")
    get guide_concept_path("missing")
    expect(response).to have_http_status(:not_found)
  end

  it "keeps concept identifiers unique and related concepts resolvable" do
    concepts = Guide::Registry::CATEGORIES.flat_map(&:concepts)
    expect(concepts.map(&:id)).to match_array(Guide::Registry::CONCEPTS.keys)
    expect(concepts.flat_map(&:related).uniq - Guide::Registry::CONCEPTS.keys).to be_empty
    expect(MusicalIdentity::Palette::CHARACTERS.keys).to eq(MusicalIdentity::Palette::COLORS.keys)
  end
end
