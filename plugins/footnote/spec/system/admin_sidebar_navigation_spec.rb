# frozen_string_literal: true

RSpec.describe "Admin | Footnote settings" do
  fab!(:admin)

  before { sign_in(admin) }

  it "finds the footnote settings under Composer › Formatting in All settings" do
    visit("/admin/features/community/composer/formatting")
    find(".admin-feature-tab__advanced").click

    expect(page).to have_css(".row.setting[data-setting='enable_markdown_footnotes']")
  end
end
