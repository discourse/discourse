# frozen_string_literal: true

RSpec.describe AdminUnusedFeatures do
  it "has features and tabs that are switched off" do
    SiteSetting.enable_badges = true
    SiteSetting.enable_gifs = false
    expect(described_class.ids).to include("emoji-and-reactions/gifs")
    expect(described_class.ids).not_to include("badges")

    SiteSetting.enable_badges = false
    expect(described_class.ids).to include("badges")
  end

  it "has features until the site uses them" do
    expect(described_class.ids).to include("webhooks", "groups")

    Fabricate(:web_hook)
    Fabricate(:group)
    expect(described_class.ids & %w[webhooks groups]).to eq([])
  end

  it "keeps its order from Sunday to Saturday" do
    week = described_class.this_week(Date.new(2026, 12, 20))
    next_week = described_class.this_week(Date.new(2026, 12, 27))

    expect(described_class.this_week(Date.new(2026, 12, 26))).to eq(week)
    expect(next_week).not_to eq(week)
    expect(next_week).to match_array(week)
  end

  it "leaves the others where they are when one is taken into use" do
    week = described_class.this_week
    Fabricate(:web_hook)
    expect(described_class.this_week).to eq(week - ["webhooks"])
  end

  context "with plugins" do
    before { skip("needs plugins") if !SiteSetting.has_setting?(:solved_enabled) }

    it "checks features and models that exist" do
      known =
        AdminFeatureData
          .as_json
          .dig("adminIa", "features")
          .flat_map do |feature|
            id = feature["item"]["id"]
            [id, *feature["tabs"]&.map { "#{id}/#{_1["id"]}" }]
          end
      expect(described_class::RECORDS.keys - known).to eq([])
      expect(described_class::RECORDS.values.reject(&:safe_constantize)).to eq([])
    end

    it "has Solved until a category uses it" do
      expect(described_class.ids).to include("solved")

      category = Fabricate(:category)
      DiscourseSolved::CategorySetting.create!(category:, enable_accepted_answers: true)
      expect(described_class.ids).not_to include("solved")
    end
  end
end
