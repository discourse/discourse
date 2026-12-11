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

    advanced_settings = I18n.t("js.category.show_advanced")
    # The template renders whitespace around the link, even before punctuation.
    hint =
      I18n.t(
        "js.category_types.documentation.permission_hint",
        settings: " #{advanced_settings} ",
      ).squish
    expect(page).to have_content(hint)
    click_link advanced_settings
    expect(page).to have_current_path("/new-category/security")
    expect(permission_row).to have_group_permission(Group[:staff].name)
    # Only the everyone group has a label instead of a link.
    find(".permission-row:has(.group-name-label) .create-toggle").click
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

  it "publishes an admin's topic to a chosen new section" do
    Fabricate(:documentation_index, category:, index_topic_id: -1)
    category_page.visit(category)
    category_page.new_topic_button.click
    composer.fill_title("How to install the documentation tools")
    composer.fill_content("Follow these steps to install the documentation tools.")
    expect(section_chooser).to have_selected_name(I18n.t("js.documentation.placement.optional"))
    section_chooser.expand
    section_chooser.search("Installation")
    expect(section_chooser).to have_create_option("Installation")
    section_chooser.press_enter_in_filter
    expect(section_chooser).to have_selected_name("Installation")
    section_chooser.expand
    section_chooser.select_row_by_name(I18n.t("js.documentation.placement.no_section"))
    expect(section_chooser).to have_selected_name(I18n.t("js.documentation.placement.optional"))
    section_chooser.expand
    section_chooser.search("Installation")
    expect(section_chooser).to have_create_option("Installation")
    section_chooser.press_enter_in_filter
    composer.create
    expect(page).to have_current_path(%r{/t/how-to-install-the-documentation-tools/})
    topic_path = page.current_path
    category_page.visit(category)
    expect(sidebar).to have_link_in_section(
      "How to install the documentation tools",
      "Installation",
      href: topic_path,
    )
  end

  it "discards a draft section along with its topic" do
    Fabricate(:documentation_index, category:, index_topic_id: -1)
    category_page.visit(category)
    category_page.new_topic_button.click
    composer.fill_title("Documentation still in progress")
    composer.fill_content("This topic and its section are only a draft.")
    section_chooser.expand
    section_chooser.search("Draft guides")
    section_chooser.press_enter_in_filter
    expect(section_chooser).to have_selected_name("Draft guides")

    composer.discard
    PageObjects::Modals::DiscardDraft.new.click_discard

    expect(composer).to be_closed
    category_page.visit(category)
    category_page.new_topic_button.click
    expect(section_chooser).to have_selected_name(I18n.t("js.documentation.placement.optional"))
    section_chooser.expand
    section_chooser.search("Draft guides")
    expect(section_chooser).to have_create_option("Draft guides")
  end

  it "lets an admin choose an existing sidebar section inline" do
    SiteSetting.enable_composer_redesign = false
    index = Fabricate(:documentation_index, category:, index_topic_id: -1)
    section = Fabricate(:documentation_sidebar_section, index:, title: "Reference")
    category_page.visit(category)
    category_page.new_topic_button.click
    composer.fill_title("A reference for workspace settings")
    composer.fill_content("Use this reference to configure your workspace settings.")
    section_chooser.expand
    section_chooser.search("reference")
    expect(section_chooser).to have_option_name(section.title)
    expect(section_chooser).to have_no_option_name("reference")
    section_chooser.select_row_by_name(section.title)
    section_chooser.expand
    section_chooser.search("Unused name")
    section_chooser.collapse_with_escape
    expect(section_chooser).to have_selected_name(section.title)
    composer.create
    expect(page).to have_current_path(%r{/t/a-reference-for-workspace-settings/})
    topic_path = page.current_path
    category_page.visit(category)
    expect(sidebar).to have_link_in_section(
      "A reference for workspace settings",
      section.title,
      href: topic_path,
    )
    category_page.new_topic_button.click
    section_chooser.expand
    section_chooser.search("Unused name")
    expect(section_chooser).to have_create_option("Unused name")
  end

  it "shows and changes the current section when editing a topic" do
    index = Fabricate(:documentation_index, category:, index_topic_id: -1)
    source = Fabricate(:documentation_sidebar_section, index:, title: "Reference")
    destination = Fabricate(:documentation_sidebar_section, index:, title: "Guides")
    topic = Fabricate(:topic_with_op, category:)
    Fabricate(
      :documentation_sidebar_link,
      sidebar_section: source,
      topic:,
      href: topic.relative_url,
      title: "Custom label",
    )
    topic_page.visit_topic(topic)
    topic_page.expand_post_actions(topic.first_post)
    topic_page.click_post_action_button(topic.first_post, :edit)
    expect(section_chooser).to have_selected_name(source.title)
    section_chooser.expand
    section_chooser.select_row_by_name(destination.title)
    composer.create
    expect(composer).to be_closed
    category_page.visit(category)
    expect(sidebar).to have_link_in_section(
      "Custom label",
      destination.title,
      href: topic.relative_url,
    )
    expect(sidebar).to have_section_link("Custom label", href: topic.relative_url, count: 1)
  end

  it "keeps the automatic section link-only across a category save" do
    category = Fabricate(:documentation_category)
    index = Fabricate(:documentation_index, category:, index_topic_id: -1)
    Fabricate(:documentation_sidebar_section, index:, title: "All guides", auto_index: true)
    editor.visit_doc_index_tab(category)
    editor.toggle_section_add_menu("All guides")
    expect(editor).to have_link_only_add_menu
    editor.toggle_section_add_menu("All guides")
    editor.rename_section("All guides", to: "Guides")
    editor.save_category
    expect(editor).to have_no_pending_changes
    page.refresh
    editor.toggle_section_add_menu("Guides")
    expect(editor).to have_link_only_add_menu
  end

  it "allows existing placements but hides section creation when the index is full" do
    index = Fabricate(:documentation_index, category:, index_topic_id: -1)
    parent = Fabricate(:documentation_sidebar_section, index:, title: "Reference")
    Fabricate(:documentation_sidebar_section, index:, title: "Settings", parent_section: parent)
    hidden = Fabricate(:documentation_sidebar_section, index:, title: "Hidden")
    hidden_topic = Fabricate(:topic, visible: false, category:)
    Fabricate(
      :documentation_sidebar_link,
      sidebar_section: hidden,
      topic: hidden_topic,
      href: hidden_topic.relative_url,
    )

    stub_const(Documentation::Index, :MAX_SECTIONS, 3) do
      category_page.visit(category)
      category_page.new_topic_button.click
      section_chooser.expand
      expect(section_chooser).to have_no_option_name("Hidden")
      section_chooser.search("More guides")
      expect(section_chooser).to have_no_results
      expect(section_chooser).to have_no_option_name("More guides")
      section_chooser.search("Settings")
      section_chooser.select_row_by_name("Reference / Settings")
      section_chooser.expand
      section_chooser.select_row_by_name(I18n.t("js.documentation.placement.no_section"))
      expect(section_chooser).to have_selected_name(I18n.t("js.documentation.placement.optional"))
    end
  end

  it "omits full sections while keeping available subsections in the composer" do
    index = Fabricate(:documentation_index, category:, index_topic_id: -1)
    parent = Fabricate(:documentation_sidebar_section, index:, title: "Reference")
    Fabricate(:documentation_sidebar_link, sidebar_section: parent, title: "Start", href: "/about")
    Fabricate(:documentation_sidebar_section, index:, title: "Settings", parent_section: parent)
    stub_const(Documentation::Index, :MAX_LINKS_PER_SECTION, 1) do
      category_page.visit(category)
      category_page.new_topic_button.click
      section_chooser.expand
      expect(section_chooser).to have_option_name("Reference / Settings")
      expect(section_chooser).to have_subsection("Settings", under: "Reference")
      expect(section_chooser).to have_no_option_name("Reference")
      section_chooser.search("Reference")
      expect(section_chooser).to have_no_option_name("Reference")
      section_chooser.select_row_by_name("Reference / Settings")
      expect(section_chooser).to have_displayed_selection("Settings")
    end
  end

  it "asks moderators to have an admin enable the plugin" do
    SiteSetting.documentation_enabled = false
    SiteSetting.moderators_manage_categories = true
    sign_in(Fabricate(:moderator))

    category_page.visit_new_category
    card = settings.documentation_card

    plugin_name = Discourse.plugins_by_name.fetch("documentation").humanized_name

    expect(card).to have_button(I18n.t("category_types.documentation.name"), disabled: true)
    expect(card).to have_content(I18n.t("js.category.choose_type.requires_plugin", plugin_name:))
    expect(card).to have_button(
      I18n.t("js.category.choose_type.ask_admin_to_enable_plugin", plugin_name:),
    )
  end

  it "preserves the topic index when the Documentation type is added and removed" do
    topic = Fabricate(:topic_with_op, category:)
    index = Fabricate(:documentation_index, category:, index_topic: topic)
    section = Fabricate(:documentation_sidebar_section, index:)
    Fabricate(
      :documentation_sidebar_link,
      sidebar_section: section,
      title: "Reference",
      href: "/about",
    )
    category_page.visit_general(category)
    settings.add_documentation_type
    banner.click_save

    expect(settings).to have_editor_tab
    editor.switch_to_doc_index_tab
    expect(editor).to have_topic_mode

    category_page.visit_general(category)
    settings.remove_documentation_type
    banner.click_save

    expect(banner).to be_hidden
    expect(settings).to have_no_editor_tab

    topic_page.visit_topic(topic)
    expect(sidebar).to have_section("categories")

    category_page.visit_general(category)
    settings.add_documentation_type
    banner.click_save
    expect(banner).to be_hidden
    editor.visit_doc_index_tab(category)
    expect(editor).to have_selected_topic(topic)
    category_page.visit(category)
    expect(sidebar).to have_section_link("Reference", href: "/about")
  end

  it "restores the default sidebar on removing Documentation from a subcategory with a visual index" do
    parent = Fabricate(:documentation_category)
    child = Fabricate(:documentation_category, parent_category: parent)
    topic = Fabricate(:topic_with_op, category: child)
    [parent, child].each do |category|
      index = Fabricate(:documentation_index, category:, index_topic_id: -1)
      section = Fabricate(:documentation_sidebar_section, index:)
      Fabricate(
        :documentation_sidebar_link,
        sidebar_section: section,
        title: category.name,
        href: "/about",
      )
    end

    topic_page.visit_topic(topic)
    expect(sidebar).to have_section_link(child.name, href: "/about")
    category_page.visit(child)
    category_page.new_topic_button.click
    expect(section_chooser).to have_selected_name(I18n.t("js.documentation.placement.optional"))
    within_window(open_new_window) do
      category_page.visit_general(parent, child)
      settings.remove_documentation_type
      banner.click_save
      expect(banner).to be_hidden
    end
    expect(sidebar).to have_section("categories")
    expect(section_chooser).to be_hidden
    category_page.visit(child)
    expect(sidebar).to have_section("categories")
    category_page.visit(parent)
    expect(sidebar).to have_section_link(parent.name, href: "/about")
  end

  def documentation_scripts
    page.evaluate_script(
      "performance.getEntriesByType('resource').map((entry) => entry.name)",
    ).grep(%r{/plugins/documentation_.*\.js$})
  end
end
