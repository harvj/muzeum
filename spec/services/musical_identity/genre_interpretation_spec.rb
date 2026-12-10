require "rails_helper"

RSpec.describe MusicalIdentity::GenreInterpretation do
  def votes(**terms)
    terms.map { |name, count| { "name" => name.to_s, "count" => count } }
  end

  it "orders two affinities using relative vote evidence without counting duplicate tags" do
    metadata = {
      "genres" => votes("jazz-funk": 4, "jazz": 5, "funk": 3),
      "tags" => votes("jazz": 5, "female vocalists": 200, "synth pop": 2)
    }
    result = described_class.call(metadata)
    expect(result).to include("colors" => %w[light-green blue], "scores" => { "light-green" => 20, "blue" => 12, "gray" => 8, "pink" => 4 })
    expect(result.fetch("terms").pluck("term")).to contain_exactly("jazz-funk", "jazz", "funk", "synth pop")
    expect(described_class.call(metadata.transform_values(&:reverse))).to eq(result)
  end

  it "distinguishes a hybrid and similarly named musical traditions" do
    expect(described_class.call("genres" => votes("post-metal": 4)).fetch("colors")).to eq(%w[black orange])
    expect(described_class.call("genres" => votes("afrobeat": 3)).fetch("colors")).to eq(%w[blue light-green])
    expect(described_class.call("genres" => votes("afrobeats": 3)).fetch("colors")).to eq(%w[pink])
    expect(described_class.call("genres" => votes("funk carioca": 3)).fetch("colors")).to eq(%w[gray])
  end

  it "uses sparse votes, ignores off-Guide and negative votes, and resolves diffuse evidence" do
    sparse = votes("jazz": 1, "rock": 100, "regional mexicano": 100, "metal": -10)
    expect(described_class.call("genres" => sparse)).to include("colors" => [ "light-green" ], "outcome" => "assigned")
    unsupported = votes("rock": 100, "regional mexicano": 100, "metal": -10)
    expect(described_class.call("genres" => unsupported)).to include("colors" => [], "outcome" => "insufficient")
    diffuse = votes("jazz": 5, "metal": 5, "reggae": 30, "ambient": 5, "hip hop": 5)
    expect(described_class.call("genres" => diffuse)).to include("colors" => %w[black yellow], "outcome" => "assigned",
      "ties" => [ %w[black yellow light-green purple] ])
  end
  it "selects two defining affinities despite weaker genres, and separates alternative rock from indie rock" do
    mixed = votes("indie rock": 4, "alternative country": 4, "ambient": 2, "classic rock": 2)
    result = described_class.call("genres" => mixed)
    expect(result).to include("colors" => %w[salmon beige], "outcome" => "assigned")
    expect(result["scores"]).to include("brown" => 8, "yellow" => 8)
    expect(described_class.call("genres" => votes("alternative rock": 4)).fetch("colors")).to eq([ "brown" ])
    expect(described_class.call("genres" => votes("power pop": 4)).fetch("colors")).to eq([ "salmon" ])
  end

  it "selects a secondary by Guide order when the next affinities are tied" do
    result = described_class.call("genres" => votes("jazz": 6, "funk": 4, "ambient": 4))
    expect(result).to include("colors" => %w[light-green yellow], "outcome" => "assigned", "ties" => [ %w[yellow blue] ])
  end
end
