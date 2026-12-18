# frozen_string_literal: true

describe "Admin search for chat pages" do
  fab!(:current_user, :admin)
  let(:command_center) { PageObjects::Modals::CommandCenter.new }

  before do
    chat_system_bootstrap
    sign_in(current_user)
  end

  it "finds the incoming webhooks tab" do
    visit "/admin"
    expect(page).to have_css(".admin-home")
    send_keys([SystemHelpers::PLATFORM_KEY_MODIFIER, "/"])
    command_center.fill_query("incoming webhooks")

    expect(command_center).to have_item("admin:feature:talk-together/chat/incoming-webhooks")
  end
end
