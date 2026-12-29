# frozen_string_literal: true

describe "Viewing sidebar mobile", mobile: true do
  fab!(:user)
  let(:sidebar_dropdown) { PageObjects::Components::SidebarHeaderDropdown.new }

  before { sign_in(user) }

  it "lets users dismiss the sidebar by tapping outside or using a menu item" do
    visit("/latest")

    expect(sidebar_dropdown).to be_hidden

    sidebar_dropdown.click

    expect(sidebar_dropdown).to be_visible
    expect(sidebar_dropdown).to have_no_keyboard_shortcuts_button

    sidebar_dropdown.click_outside

    expect(sidebar_dropdown).to be_hidden

    sidebar_dropdown.click
    expect(sidebar_dropdown).to be_visible
    sidebar_dropdown.click_topics_link
    expect(sidebar_dropdown).to be_hidden

    sidebar_dropdown.click
    expect(sidebar_dropdown).to be_visible
    sidebar_dropdown.click_categories_header_button
    expect(sidebar_dropdown).to be_hidden
  end
end
