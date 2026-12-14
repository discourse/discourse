# frozen_string_literal: true

RSpec.describe "Doc index unsaved navigation" do
  fab!(:admin)
  fab!(:category) { Fabricate(:documentation_category, skip_category_definition: true) }
  fab!(:index) { Fabricate(:documentation_index, category: category, index_topic_id: -1) }
  fab!(:section) do
    Fabricate(:documentation_sidebar_section, index: index, title: "Original section", position: 0)
  end
  fab!(:link) do
    Fabricate(
      :documentation_sidebar_link,
      sidebar_section: section,
      title: "Original link",
      href: "https://example.com/docs",
      position: 0,
    )
  end

  let(:editor) { PageObjects::Components::DocIndexEditor.new }
  let(:sidebar) { PageObjects::Components::DocCategorySidebar.new }

  before do
    SiteSetting.documentation_enabled = true
    SiteSetting.documentation_index_editor = true
    SiteSetting.enable_simplified_category_creation = true
    sign_in(admin)
  end

  def edit_title(title)
    within ".doc-category-index-editor__section" do
      find(".doc-category-index-editor__section-title").fill_in(with: title)
    end
  end

  def switch_tab(name)
    find(".edit-category-#{name} a").click
  end

  it "leaves a pristine index without a warning or dirtying the form" do
    editor.visit_doc_index_tab(category)
    switch_tab("general")
    expect(page).to have_current_path("/c/#{category.slug}/edit/general")
    expect(page).to have_no_css(".dialog-container")
    expect(page).to have_no_content(
      I18n.t("js.documentation.category_settings.sidebar_structure_editor.unsaved_navigation"),
    )
    switch_tab("documentation")
    switch_tab("general")
    expect(page).to have_no_content(
      I18n.t("js.documentation.category_settings.sidebar_structure_editor.unsaved_navigation"),
    )
  end

  it "supports staying, and discards only index changes when leaving" do
    visit "/c/#{category.slug}/edit/general"
    find("input[name='name']").fill_in(with: "Unrelated category edit")
    switch_tab("documentation")
    edit_title("Unsaved index title")
    switch_tab("general")
    click_button I18n.t("js.documentation.category_settings.sidebar_structure_editor.stay")
    expect(page).to have_current_path("/c/#{category.slug}/edit/documentation")
    expect(editor).to have_section_title("Unsaved index title")
    switch_tab("general")
    click_button I18n.t(
                   "js.documentation.category_settings.sidebar_structure_editor.discard_and_leave",
                 )
    expect(page).to have_current_path("/c/#{category.slug}/edit/general")
    expect(page).to have_field("name", with: "Unrelated category edit")
    switch_tab("documentation")
    expect(editor).to have_section_title("Original section")
    expect(editor).to have_no_section_title("Unsaved index title")
    editor.save_category
    expect(editor).to have_no_pending_changes
    expect(category.reload.name).to eq("Unrelated category edit")
    expect(section.reload.title).to eq("Original section")
  end

  it "asks before following a legacy Docs link from an unsaved sidebar preview" do
    GlobalSetting.stubs(:docs_path).returns("docs")
    SiteSetting.documentation_docs_legacy_enabled = true
    SiteSetting.documentation_homepage = "/about"
    link.update!(href: "/docs")

    editor.visit_doc_index_tab(category)
    edit_title("Draft section")
    sidebar.click_section_link(link.title)
    click_button I18n.t("js.documentation.category_settings.sidebar_structure_editor.stay")
    expect(page).to have_current_path("/c/#{category.slug}/edit/documentation")
    expect(editor).to have_section_title("Draft section")

    sidebar.click_section_link(link.title)
    click_button I18n.t(
                   "js.documentation.category_settings.sidebar_structure_editor.discard_and_leave",
                 )
    expect(page).to have_current_path("/about")
    expect(section.reload.title).to eq("Original section")
  end

  it "warns about unfinished links and discards their validation state" do
    editor.visit_doc_index_tab(category)
    find(".doc-category-index-editor__section-actions .section-add-menu-trigger").click
    click_button I18n.t(
                   "js.documentation.category_settings.sidebar_structure_editor.add_menu.link",
                 ),
                 exact: true
    switch_tab("general")
    click_button I18n.t(
                   "js.documentation.category_settings.sidebar_structure_editor.discard_and_leave",
                 )
    switch_tab("documentation")
    expect(page).to have_no_css(".doc-category-index-editor__link-card.--editing")
    expect(page).to have_css(".doc-category-index-editor__link", count: 1)
    edit_title("Valid later change")
    editor.save_category
    expect(editor).to have_no_pending_changes
    expect(index.reload.sidebar_sections.first.title).to eq("Valid later change")
  end

  it "preserves a published topic when an open editor saves an older sidebar" do
    editor.visit_doc_index_tab(category)
    edit_title("Draft section")
    post =
      PostCreator.create!(
        admin,
        title: "A newly published guide",
        raw: "Instructions for configuring your new workspace.",
        category: category.id,
        doc_sidebar_section_id: section.id,
      )
    editor.save_category

    expect(page).to have_text(I18n.t("documentation.errors.sidebar_changed"))
    expect(section.reload.title).to eq("Original section")
    expect(index.reload.indexed_topic_ids).to include(post.topic_id)
  end

  it "uses the last saved index as the discard baseline" do
    editor.visit_doc_index_tab(category)
    edit_title("Saved title")
    editor.save_category
    expect(editor).to have_no_pending_changes
    edit_title("Saved again")
    editor.save_category
    expect(editor).to have_no_pending_changes
    edit_title("Later unsaved title")
    switch_tab("general")
    click_button I18n.t(
                   "js.documentation.category_settings.sidebar_structure_editor.discard_and_leave",
                 )
    switch_tab("documentation")
    expect(editor).to have_section_title("Saved again")
    expect(editor).to have_no_section_title("Later unsaved title")
    expect(index.reload.sidebar_sections.first.title).to eq("Saved again")
  end
end
