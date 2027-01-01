#frozen_string_literal: true

describe "Admin Customize Emoji Page" do
  fab!(:current_user, :admin)

  let(:emojis_page) { PageObjects::Pages::AdminEmojis.new }
  let(:dialog) { PageObjects::Components::Dialog.new }
  let(:settings_page) { PageObjects::Pages::AdminSiteSettings.new }

  before do
    Fabricate(:custom_emoji)

    sign_in(current_user)
  end

  # parity: emoji.happy-path
  # parity: emoji.delete
  it "lists custom emojis and lets the admin delete one" do
    emojis_page.visit_page
    expect(emojis_page).to have_emoji_listed("joffrey_facepalm")

    emojis_page.delete_emoji("joffrey_facepalm")
    dialog.click_danger
    expect(emojis_page).to have_no_emoji_listed("joffrey_facepalm")
  end

  # parity: emoji.settings.page
  it "can see emoji site settings" do
    emojis_page.visit_page
    emojis_page.click_tab("settings")
    expect(settings_page).to have_setting("enable_emoji")
  end
end
