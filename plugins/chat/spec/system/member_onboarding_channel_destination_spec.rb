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
    chooser = onboarding.destination_chooser
    chooser.search(channel.name)
    expect(chooser).to have_option_icon(channel.id, "d-chat")
    chooser.select(channel.id)
    expect(onboarding).to have_selected_destination(channel.name)
    expect(onboarding.destination_chooser).to have_icon("d-chat")
    onboarding.editor.submit
    expect(onboarding).to have_saved_item("Say hello")
    expect(onboarding).to have_preview_link("/chat/c/#{channel.slug}/#{channel.id}")
    page.refresh
    onboarding.edit_item("Say hello")
    expect(onboarding).to have_selected_destination(channel.name)
    expect(onboarding.destination_chooser).to have_icon("d-chat")
  end
end
