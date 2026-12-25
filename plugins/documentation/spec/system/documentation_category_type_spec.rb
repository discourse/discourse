# frozen_string_literal: true

RSpec.describe "Documentation category type" do
  fab!(:admin)
  fab!(:category, :category_with_definition)

  let(:banner) { PageObjects::Components::AdminChangesBanner.new }
  let(:category_page) { PageObjects::Pages::Category.new }
  let(:category_type_card) { PageObjects::Components::CategoryTypeCard.new }
  let(:composer) { PageObjects::Components::Composer.new }
  let(:editor) { PageObjects::Components::DocIndexEditor.new }
  let(:permission_row) { PageObjects::Components::CategoryPermissionRow.new }
  let(:settings) { PageObjects::Components::DocCategorySettings.new }
  let(:topic_page) { PageObjects::Pages::Topic.new }
  let(:sidebar) { PageObjects::Components::DocCategorySidebar.new }
  let(:section_chooser) { PageObjects::Components::DocComposerSectionChooser.new }

  before do
    SiteSetting.documentation_enabled = true
    SiteSetting.documentation_index_editor = true
    sign_in(admin)
  end

  it "lets admins adjust who can create topics from the visibility hint" do
    SiteSetting.documentation_enabled = false
    category_page.visit_new_category
    settings.documentation_card.click
    settings.fill_category_name("Product docs")

    hint =
      I18n.t(
        "js.category_types.documentation.permission_hint",
        settings: I18n.t("js.category.show_advanced"),
      )
    expect(page).to have_content(hint)
    click_link I18n.t("js.category.show_advanced")
    expect(page).to have_current_path("/new-category/security")
    expect(permission_row).to have_group_permission(Group[:staff].name)
    permission_row.toggle_group_permission(Group[:everyone].name, "create")
    editor.switch_to_general_tab

    expect(page).to have_field(I18n.t("js.category.name_and_style"), with: "Product docs")
    expect(page).to have_no_content(hint)
  end

  it "lets admins draft the first sidebar before enabling Documentation on save" do
    SiteSetting.documentation_enabled = false
    category_page.visit_new_category
    expect(settings).to have_documentation_card_icon
    accent = category_type_card.icon_color("documentation")
    expect(accent).not_to eq(category_type_card.icon_color("discussion"))
    page.execute_script("performance.clearResourceTimings()")
    settings.documentation_card.click
    expect(category_page).to have_style_icon("book", color: accent)
    settings.fill_category_name("Product docs")
    expect(documentation_scripts).to be_empty

    editor.switch_to_doc_index_tab
    expect(editor).to have_editor
    expect(documentation_scripts).not_to be_empty
    expect(page).to have_no_content(I18n.t("js.category.type_settings_schema.site_settings"))
    editor.add_section(title: "Getting started")
    editor.add_manual_link(title: "About this site", url: "/about")
    expect(sidebar).to have_section_link("About this site", href: "/about")
    banner.click_save

    expect(page).to have_current_path(%r{\A/c/product-docs/\d+\z})
    expect(sidebar).to have_section_link("About this site", href: "/about")
    page.refresh
    expect(sidebar).to have_section_link("About this site", href: "/about")

    category_page.click_edit_category
    editor.switch_to_doc_index_tab
    expect(page).to have_current_path("/c/product-docs/edit/documentation")
    expect(editor).to have_link_in_section("About this site", "Getting started")
    expect(settings).to have_editor_tab
    expect(editor).to have_editor
    expect(page).to have_button(
      I18n.t("js.documentation.category_settings.sidebar_structure_editor.add_section"),
      disabled: false,
    )
    expect(category_page).to have_no_setting_tab("doc-index")
  end

  it "keeps the plugin disabled when the admin removes Documentation before saving" do
    SiteSetting.documentation_enabled = false
    category_page.visit_new_category
    settings.documentation_card.click
    settings.fill_category_name("Product discussion")
    editor.switch_to_doc_index_tab
    editor.add_section(title: "Getting started")
    editor.switch_to_general_tab
    expect(sidebar).to have_section("categories")
    category_page.toggle_advanced_settings
    settings.remove_documentation_type
    expect(settings).to have_no_editor_tab
    banner.click_save

    expect(page).to have_current_path(%r{\A/c/product-discussion/\d+\z})
    plugins = PageObjects::Pages::AdminPluginsList.new.visit
    expect(plugins).to have_plugin_disabled("documentation")

    plugins.toggle_plugin("documentation")
    expect(plugins).to have_plugin_enabled("documentation")
    category_page.visit_general(Category.find_by!(name: "Product discussion"))
    expect(settings).to have_no_editor_tab
  end

  it "builds sections and manual links before creating the category" do
    category_page.visit_new_category
    settings.documentation_card.click
    settings.fill_category_name("Product guides")
    editor.switch_to_doc_index_tab
    expect(page).to have_current_path("/new-category/documentation")
    expect(editor).to have_editor
    expect(page).to have_no_css(".doc-category-index-tab__mode-selector")
    expect(page).to have_no_button(
      I18n.t("js.documentation.category_settings.sidebar_structure_editor.unindexed_topics.review"),
    )
    header = find(".doc-category-index-tab__header")
    bulk_select =
      header.find_button(
        I18n.t("js.documentation.category_settings.sidebar_structure_editor.batch_edit"),
        disabled: true,
      )
    expect(bulk_select.evaluate_script("this.getBoundingClientRect().right")).to be_within(1).of(
      header.evaluate_script("this.getBoundingClientRect().right"),
    )
    editor.add_section(title: "Installation")
    editor.toggle_section_add_menu("Installation")
    within(".section-add-menu-content") do
      expect(page).to have_no_button(
        I18n.t("js.documentation.category_settings.sidebar_structure_editor.add_menu.topic"),
        exact: true,
      )
      expect(page).to have_button(
        I18n.t("js.documentation.category_settings.sidebar_structure_editor.add_menu.link"),
        exact: true,
      )
      click_button(
        I18n.t("js.documentation.category_settings.sidebar_structure_editor.add_menu.subsection"),
      )
    end
    find_field(
      I18n.t(
        "js.documentation.category_settings.sidebar_structure_editor.section_title_placeholder",
      ),
      with: "",
    ).fill_in(with: "Setup")
    editor.add_manual_link(title: "About this site", url: "/about")
    expect(sidebar).to have_section_link("About this site", href: "/about")
    editor.edit_link("About this site")
    expect(page).to have_field(with: "/about")
    expect(page).to have_no_button(
      I18n.t("js.documentation.category_settings.sidebar_structure_editor.switch_to_topic"),
    )
    find_field(
      I18n.t("js.documentation.category_settings.sidebar_structure_editor.link_url_placeholder"),
    ).fill_in(with: "")

    editor.switch_to_general_tab
    banner.click_save
    expect(page).to have_content(
      I18n.t(
        "js.documentation.category_settings.sidebar_structure_editor.validation_empty_link_url",
      ),
    )
    editor.switch_to_doc_index_tab
    editor.edit_link("About this site")
    url =
      find_field(
        I18n.t("js.documentation.category_settings.sidebar_structure_editor.link_url_placeholder"),
      )
    url.fill_in(with: "/about")
    url.send_keys(:enter)
    editor.add_section(title: "Reference")
    editor.switch_to_general_tab
    banner.click_save

    expect(page).to have_current_path(%r{\A/c/product-guides/\d+\z})
    page.refresh
    expect(sidebar).to have_section_link("About this site", href: "/about")
    category_page.click_edit_category
    editor.switch_to_doc_index_tab
    expect(editor).to have_section_order(%w[Installation Setup Reference])
    expect(editor).to have_link_in_section("About this site", "Setup")
    editor.toggle_section_add_menu("Setup")
    expect(page).to have_button(
      I18n.t("js.documentation.category_settings.sidebar_structure_editor.add_menu.topic"),
      exact: true,
    )
  end

  it "creates initial sections before the category has topics" do
    category_page.visit_new_category
    settings.documentation_card.click
    settings.fill_category_name("Product guides")
    editor.switch_to_doc_index_tab
    editor.add_section(title: "Installation")
    editor.add_section(title: "Reference")
    banner.click_save

    expect(page).to have_current_path(%r{\A/c/product-guides/\d+\z})
    expect(sidebar).to have_section("categories")
    category_page.click_edit_category
    editor.switch_to_doc_index_tab
    expect(editor).to have_section_order(%w[Installation Reference])
    expect(sidebar).to have_empty_preview
    editor.switch_to_mode("mode_topic")
    expect(editor).to have_topic_mode
    expect(sidebar).to have_section("categories")
    editor.switch_to_mode("mode_direct")
    editor.add_manual_link(title: "About this site", url: "/about")
    expect(sidebar).to have_section_link("About this site", href: "/about")

    category = Category.find_by!(name: "Product guides")
    sign_in(Fabricate(:user))
    category_page.visit(category)
    expect(sidebar).to have_section("categories")
    topic_page.visit_topic(Fabricate(:topic_with_op, category:))
    expect(sidebar).to have_section("categories")
  end

  it "enables the editor after adding Documentation to an existing category" do
    SiteSetting.documentation_enabled = false
    category_page.visit_general(category)
    expect(settings).to have_no_editor_tab
    settings.add_documentation_type
    banner.click_save

    expect(settings).to have_editor_tab
    page.execute_script("performance.clearResourceTimings()")
    editor.switch_to_doc_index_tab
    expect(editor).to have_editor
    expect(documentation_scripts).not_to be_empty
  end

  it "offers to include existing topics during conversion" do
    topics = Fabricate.times(2, :topic_with_op, category:)
    category.update!(topic_count: topics.size)
    category_page.visit_general(category)
    settings.add_documentation_type
    click_button(I18n.t("js.documentation.setup.add_all"))
    banner.click_save

    expect(banner).to be_hidden
    expect(settings).to have_editor_tab
    editor.visit_doc_index_tab(category)
    topics.each do |topic|
      expect(editor).to have_link_in_section(topic.title, I18n.t("documentation.all_topics"))
    end
  end

  def documentation_scripts
    page.evaluate_script(
      "performance.getEntriesByType('resource').map((entry) => entry.name)",
    ).grep(%r{/plugins/documentation_.*\.js$})
  end
end
