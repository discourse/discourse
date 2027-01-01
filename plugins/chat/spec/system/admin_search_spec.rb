# frozen_string_literal: true

describe "Admin Search Plugin Pages" do
  fab!(:current_user, :admin)
  let(:search_modal) { PageObjects::Modals::AdminSearch.new }
  let(:sidebar) { PageObjects::Components::NavigationMenu::Sidebar.new }

  before do
    SiteSetting.enable_command_center = false
    sign_in(current_user)
  end

  # parity: plugin-chat.admin-search
  it "can find admin plugin pages in admin search" do
    visit "/admin"
    sidebar.click_search_input
    search_modal.search("incoming webhooks")

    expect(search_modal.find_result("page", 0)).to have_content(
      I18n.t("js.chat.incoming_webhooks.title"),
    )
    expect(search_modal.find_result("page", 0)).to have_content(
      I18n.t("js.chat.incoming_webhooks.header_description"),
    )
  end
end
