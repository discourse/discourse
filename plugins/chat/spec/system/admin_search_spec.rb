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

    expect(command_center).to have_item("admin:feature:community/chat/incoming-webhooks")
  end

  it "has Cmd/Ctrl+K in the admin, and the channel selector has it elsewhere" do
    SiteSetting.enable_command_center = false
    visit "/admin"
    expect(page).to have_css(".admin-home")
    send_keys([SystemHelpers::PLATFORM_KEY_MODIFIER, "k"])
    expect(page).to have_css(".command-center__scope-label")

    visit "/latest"
    expect(page).to have_css("#main-outlet .topic-list, #main-outlet .empty-state, #list-area")
    send_keys([SystemHelpers::PLATFORM_KEY_MODIFIER, "k"])
    expect(page).to have_css(".chat-modal-new-message")
  end
end
