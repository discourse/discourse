# frozen_string_literal: true

describe "Admin Site Setting Topic Selector Component" do
  with_select_controls(false)

  let(:settings_page) { PageObjects::Pages::AdminSiteSettings.new }
  let(:banner) { PageObjects::Components::DFloatingControlBar.new }

  fab!(:admin)
  fab!(:topic) { Fabricate(:topic, title: "Moderator guide", fancy_title: "Moderator guide") }
  fab!(:post) { Fabricate(:post, topic: topic) }

  before { sign_in(admin) }

  # parity: all-settings.topic-chooser.configure-setting-topic
  it "can configure the setting with a topic" do
    settings_page.visit
    settings_page.type_in_search("moderator guide topic")

    expect(settings_page).to have_n_results(1)

    settings_page.find(".topic-chooser > summary").click

    expect(settings_page).to have_css("input.filter-input")

    settings_page.find("input.filter-input").fill_in(with: topic.id)
    settings_page.find(".topic-row").click

    expect(settings_page).to have_css(".selected-name", text: "Moderator guide")

    banner.click_save

    expect(settings_page).to have_overridden_topic_setting("moderator_guide_topic", value: topic.id)
  end

  # parity: all-settings.topic-chooser.load-topics-title-loading-component
  it "can load a topics title when loading the component" do
    SiteSetting.moderator_guide_topic = topic.id

    settings_page.visit
    settings_page.type_in_search("moderator guide topic")

    expect(settings_page).to have_n_results(1)

    expect(settings_page).to have_css(".selected-name", text: "Moderator guide")
  end

  context "with the new select controls" do
    let(:topic_picker) { PageObjects::Components::UiKit::DSelect.at(".d-select-topic") }

    before { SiteSetting.enable_new_select_controls = true }

    it "configures the setting with a topic found by its id, and names it when the page loads" do
      settings_page.visit
      settings_page.type_in_search("moderator guide topic")

      expect(settings_page).to have_n_results(1)

      topic_picker.search(topic.id)
      topic_picker.select(topic.id)

      expect(topic_picker).to have_name("Moderator guide")

      banner.click_save

      expect(settings_page).to have_overridden_topic_setting(
        "moderator_guide_topic",
        value: topic.id,
      )

      settings_page.visit
      settings_page.type_in_search("moderator guide topic")

      expect(topic_picker).to have_name("Moderator guide")
    end
  end
end
