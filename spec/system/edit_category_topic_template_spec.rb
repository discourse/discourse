# frozen_string_literal: true

describe "Edit category topic template" do
  fab!(:admin)
  fab!(:category)

  before { sign_in admin }

  let(:category_page) { PageObjects::Pages::Category.new }
  let(:changes_banner) { PageObjects::Components::DFloatingControlBar.new }

  it "saves the latest topic title placeholder when changes are already pending" do
    category_page.visit_edit_template(category)
    category_page.fill_topic_title_placeholder("Describe your issue")
    expect(changes_banner).to be_visible

    placeholder = "Describe your issue briefly"
    category_page.fill_topic_title_placeholder(placeholder)
    changes_banner.click_save
    expect(changes_banner).to be_hidden

    page.refresh
    expect(category_page).to have_topic_title_placeholder(placeholder)
  end
end
