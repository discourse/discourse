# frozen_string_literal: true

RSpec.describe "Member onboarding chat channel destination" do
  fab!(:admin)
  fab!(:channel) { Fabricate(:category_channel, name: "New member lounge") }
  let(:onboarding) { PageObjects::Pages::AdminMemberOnboarding.new }

  before do
    SiteSetting.enable_member_onboarding = true
    chat_system_bootstrap(admin, [channel])
    sign_in(admin)
  end

  it "lets admins search channels and retain the destination after reload" do
    onboarding.open
    onboarding.start_item
    onboarding.editor.field("title").fill_in("Say hello")
    onboarding.editor.field("button_text").fill_in("Open chat")
    onboarding.editor.field("link_type").select("chat")
    expect(onboarding).to have_destination_field("Chat channel")
    onboarding.search_destination(channel.name)
    expect(onboarding).to have_channel_option(channel)
    onboarding.select_destination(channel.name)
    expect(onboarding).to have_selected_channel(channel)
    onboarding.editor.submit
    expect(onboarding).to have_saved_item("Say hello")
    expect(onboarding).to have_preview_link("/chat/c/#{channel.slug}/#{channel.id}")
    page.refresh
    onboarding.edit_item("Say hello")
    expect(onboarding).to have_selected_channel(channel)
  end
end
