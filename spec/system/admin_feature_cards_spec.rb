# frozen_string_literal: true

describe "Admin feature cards" do
  fab!(:admin)

  before do
    SiteSetting.admin_new_navigation = true
    sign_in(admin)
  end

  it "keeps a card's title in one color under the cursor" do
    visit("/admin/features/site")

    link = first(".admin-feature-card__link")
    color = -> { link.evaluate_script("getComputedStyle(this).color") }
    color_at_rest = color.call
    link.hover

    expect(link).to match_css(":hover")
    expect(color.call).to eq(color_at_rest)
  end
end
