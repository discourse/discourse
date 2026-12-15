# frozen_string_literal: true

RSpec.describe "Doc index capacity" do
  fab!(:admin)
  fab!(:category) { Fabricate(:documentation_category, skip_category_definition: true) }
  fab!(:index) do
    Fabricate(
      :documentation_index,
      category: category,
      index_topic_id: Documentation::Index::INDEX_TOPIC_ID_DIRECT,
    )
  end
  fab!(:section) do
    Fabricate(:documentation_sidebar_section, index: index, title: "Destination", position: 0)
  end

  let(:editor) { PageObjects::Components::DocIndexEditor.new }

  before do
    SiteSetting.documentation_enabled = true
    SiteSetting.documentation_index_editor = true
    SiteSetting.enable_simplified_category_creation = true
    sign_in(admin)
  end

  def populate(section, count)
    Documentation::SidebarLink.insert_all!(
      Array.new(count) do |position|
        {
          sidebar_section_id: section.id,
          title: "Link #{section.id}-#{position}",
          href: "/link-#{section.id}-#{position}",
          position: position,
        }
      end,
    )
  end

  it "disables section creation at capacity" do
    populate(section, 1)
    (Documentation::Index::MAX_SECTIONS - 1).times do |position|
      extra =
        Fabricate(
          :documentation_sidebar_section,
          index: index,
          title: "Section #{position}",
          position: position + 1,
        )
      populate(extra, 1)
    end

    editor.visit_doc_index_tab(category)
    expect(page).to have_button(
      I18n.t("js.documentation.category_settings.sidebar_structure_editor.add_section"),
      disabled: true,
    )
    expect(page).to have_content(
      I18n.t(
        "js.documentation.category_settings.sidebar_structure_editor.section_limit",
        count: Documentation::Index::MAX_SECTIONS,
      ),
    )
  end

  it "offers a section as a link destination once it has room" do
    populate(section, Documentation::Index::MAX_LINKS_PER_SECTION)
    source = Fabricate(:documentation_sidebar_section, index: index, title: "Source", position: 1)
    populate(source, 2)
    source_title = source.sidebar_links.first.title

    editor.visit_doc_index_tab(category)
    within all(".doc-category-index-editor__section").first do
      find(".doc-category-index-editor__section-actions .section-add-menu-trigger").click
    end
    within(".section-add-menu-content") do
      expect(page).to have_button(
        I18n.t("js.documentation.category_settings.sidebar_structure_editor.add_menu.topic"),
        disabled: true,
      )
      expect(page).to have_button(
        I18n.t("js.documentation.category_settings.sidebar_structure_editor.add_menu.link"),
        disabled: true,
      )
      expect(page).to have_button(
        I18n.t("js.documentation.category_settings.sidebar_structure_editor.add_menu.subsection"),
      )
    end
    find(
      ".doc-category-index-editor__section-actions .section-add-menu-trigger",
      match: :first,
    ).click

    editor.link_row(source_title).open_menu
    expect(page).to have_css(".d-reorderable-list__move-item.--down")
    expect(page).to have_no_css(".d-reorderable-list__move-item.--list")
    expect(page).to have_no_css(".d-reorderable-list__move-item.--up")
    send_keys(:escape)
    expect(editor).to have_links_in_section("Source", count: 2)
    expect(editor).to have_links_in_section(
      "Destination",
      count: Documentation::Index::MAX_LINKS_PER_SECTION,
    )
    expect(editor).to have_no_pending_changes

    editor.move_link_to_section(section.sidebar_links.first.title, "Source")
    expect(editor).to have_links_in_section("Source", count: 3)
    editor.move_link_to_section(source_title, "Destination")
    expect(editor).to have_links_in_section("Source", count: 2)
    expect(editor).to have_link_in_section(source_title, "Destination")
  end

  it "blocks saving the category with an oversized loaded draft" do
    populate(section, Documentation::Index::MAX_LINKS_PER_SECTION + 1)
    editor.visit_doc_index_tab(category)
    within ".doc-category-index-editor__section" do
      find(".doc-category-index-editor__section-title").fill_in(with: "Changed title")
    end
    editor.save_category
    expect(page).to have_content(
      I18n.t(
        "js.documentation.category_settings.sidebar_structure_editor.link_limit",
        count: Documentation::Index::MAX_LINKS_PER_SECTION,
      ),
    )
    expect(section.reload.title).to eq("Destination")
  end
end
