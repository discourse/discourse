# frozen_string_literal: true

describe "Doc category legacy settings" do
  fab!(:admin)
  fab!(:category, :category_with_definition)
  fab!(:index_topic) { Fabricate(:topic_with_op, category: category, title: "Documentation index") }

  let(:category_page) { PageObjects::Pages::Category.new }
  let(:settings) { PageObjects::Components::DocCategorySettings.new }
  let(:banner) { PageObjects::Components::AdminChangesBanner.new }

  before do
    SiteSetting.documentation_enabled = true
    SiteSetting.documentation_index_editor = false
    SiteSetting.enable_simplified_category_creation = true
    sign_in(admin)
  end

  it "lets admins select, change, reset, and clear the index topic with the editor disabled" do
    replacement_topic = Fabricate(:topic_with_op, category: category, title: "Replacement index")
    category_page.visit_settings(category)

    expect(settings).to have_index_topic_chooser
    expect(settings).to have_no_editor_tab
    expect(banner).to be_hidden

    settings.select_index_topic(index_topic)
    banner.click_save
    expect(banner).to be_hidden
    page.refresh
    expect(settings).to have_index_topic(index_topic)

    settings.select_index_topic(replacement_topic)
    banner.click_discard
    expect(banner).to be_hidden
    expect(settings).to have_index_topic(index_topic)

    settings.select_index_topic(replacement_topic)
    banner.click_save
    expect(banner).to be_hidden
    page.refresh
    expect(settings).to have_index_topic(replacement_topic)

    settings.clear_index_topic
    banner.click_save
    expect(banner).to be_hidden
    page.refresh
    expect(settings).to have_no_index_topic
  end

  it "keeps the legacy chooser hidden when the editor is enabled" do
    SiteSetting.documentation_index_editor = true
    category_page.visit_settings(Fabricate(:documentation_category))

    expect(settings).to have_editor_tab
    expect(settings).to have_no_index_topic_chooser
  end

  it "keeps both configuration controls hidden when documentation categories are disabled" do
    SiteSetting.documentation_enabled = false
    category_page.visit_settings(category)

    expect(settings).to have_no_editor_tab
    expect(settings).to have_no_index_topic_chooser
  end

  it "keeps an existing visual index when saving unrelated legacy category settings" do
    index = Fabricate(:documentation_index, category: category, index_topic_id: -1)
    section = Fabricate(:documentation_sidebar_section, index: index, title: "Existing section")
    link = Fabricate(:documentation_sidebar_link, sidebar_section: section)
    category_page.visit_settings(category)

    expect(settings).to have_index_topic_chooser
    expect(settings).to have_no_index_topic
    expect(banner).to be_hidden

    settings.change_featured_topic_count(5)
    banner.click_save
    expect(banner).to be_hidden
    page.refresh
    expect(settings).to have_no_index_topic

    expect(index.reload).to be_mode_direct
    expect(index.sidebar_sections).to contain_exactly(section)
    expect(section.sidebar_links).to contain_exactly(link)
  end
end
