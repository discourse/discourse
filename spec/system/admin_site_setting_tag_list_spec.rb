# frozen_string_literal: true

RSpec.describe "Admin tag list site setting" do
  with_select_controls(false)

  fab!(:admin)
  fab!(:tag_1, :tag)
  fab!(:tag_2, :tag)

  let(:settings_page) { PageObjects::Pages::AdminSiteSettings.new }

  before { sign_in(admin) }

  # parity: all-settings.tag-list.saves-persists-tag-selections
  it "saves and persists tag selections" do
    settings_page.visit("digest_suppress_tags")

    tag_chooser = settings_page.tag_list_setting("digest_suppress_tags")
    tag_chooser.expand
    tag_chooser.search(tag_1.name)
    tag_chooser.select_row_by_name(tag_1.name)
    tag_chooser.search(tag_2.name)
    tag_chooser.select_row_by_name(tag_2.name)
    tag_chooser.collapse

    expect(settings_page).to have_tags_in_setting("digest_suppress_tags", [tag_1, tag_2])

    settings_page.save_setting("digest_suppress_tags")

    page.refresh

    expect(settings_page).to have_tags_in_setting("digest_suppress_tags", [tag_1, tag_2])
  end

  # parity: all-settings.tag-list.not-save-while-still-filtering
  it "does not save while the admin is still filtering" do
    settings_page.visit("digest_suppress_tags")

    tag_chooser = settings_page.tag_list_setting("digest_suppress_tags")
    tag_chooser.expand
    tag_chooser.search(tag_1.name)
    tag_chooser.select_row_by_name(tag_1.name)
    tag_chooser.search("no-such-tag")
    tag_chooser.press_enter_in_filter

    tag_chooser.search(tag_2.name)
    tag_chooser.select_row_by_name(tag_2.name)

    expect(tag_chooser).to have_selected_names(tag_1.name, tag_2.name)
    expect(settings_page.find_setting("digest_suppress_tags")).to have_css(
      ".setting-controls .btn-success",
    )
    expect(SiteSetting.digest_suppress_tags).to eq("")
  end

  context "with the new select controls" do
    with_select_controls(true)

    it "does not save while the admin is still filtering, then saves and persists the tags" do
      settings_page.visit("digest_suppress_tags")

      tag_chooser = settings_page.tag_list_setting("digest_suppress_tags")
      tag_chooser.search(tag_1.name)
      tag_chooser.select_by_name(tag_1.name)
      tag_chooser.search("no-such-tag")
      tag_chooser.press(:enter)

      tag_chooser.search(tag_2.name)
      tag_chooser.select_by_name(tag_2.name)

      expect(tag_chooser).to have_name(tag_1.name, tag_2.name)
      expect(settings_page.find_setting("digest_suppress_tags")).to have_css(
        ".setting-controls__ok",
      )
      expect(SiteSetting.digest_suppress_tags).to eq("")

      tag_chooser.close

      expect(settings_page).to have_tags_in_setting("digest_suppress_tags", [tag_1, tag_2])

      settings_page.save_setting("digest_suppress_tags")

      expect(settings_page.find_setting("digest_suppress_tags")).to have_no_css(
        ".setting-controls__ok",
      )
      expect(SiteSetting.digest_suppress_tags.split("|")).to contain_exactly(tag_1.name, tag_2.name)

      page.refresh

      expect(settings_page).to have_tags_in_setting("digest_suppress_tags", [tag_1, tag_2])
    end
  end
end
