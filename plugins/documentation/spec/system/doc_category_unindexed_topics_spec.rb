# frozen_string_literal: true

RSpec.describe "Review unindexed documentation topics" do
  fab!(:admin)
  fab!(:category, :documentation_category)
  fab!(:indexed_topic) do
    Fabricate(:topic_with_op, category: category, title: "Getting started guide")
  end
  fab!(:missing_topic) do
    Fabricate(:topic_with_op, category: category, title: "Workspace security guide")
  end
  fab!(:subcategory) { Fabricate(:category_with_definition, parent_category: category) }
  fab!(:subcategory_topic) do
    Fabricate(:topic_with_op, category: subcategory, title: "API token recipe")
  end

  let(:editor) { PageObjects::Components::DocIndexEditor.new }

  before do
    SiteSetting.documentation_enabled = true
    SiteSetting.documentation_index_editor = true
    SiteSetting.enable_simplified_category_creation = true

    index = Fabricate(:documentation_index, category: category, index_topic_id: -1)
    section = index.sidebar_sections.create!(title: "Start here", position: 0)
    section.sidebar_links.create!(
      topic_id: indexed_topic.id,
      href: indexed_topic.relative_url,
      position: 0,
    )
    index
      .sidebar_sections
      .create!(title: "Reference", position: 1)
      .sidebar_links
      .create!(title: "External reference", href: "https://example.com/reference", position: 0)
    sign_in(admin)
  end

  it "updates the topic URL and title together and saves the selection" do
    with_search_indexer_enabled do
      SearchIndexer.index(missing_topic, force: true)
      SearchIndexer.index(missing_topic.first_post, force: true)
    end
    editor.visit_doc_index_tab(category)
    editor.edit_link(indexed_topic.title)
    title = find(".doc-category-index-editor__link-title")
    title.fill_in(with: "Custom sidebar title")
    topic_field = ".doc-category-index-editor__link-edit-row .topic-chooser"
    picker = PageObjects::Components::SelectKit.new(topic_field)
    expect(page).to have_css("#{topic_field} .selected-name", text: indexed_topic.relative_url)
    picker.expand
    picker.search(missing_topic.title)
    picker.select_row_by_value(missing_topic.id)

    expect(title.value).to eq(missing_topic.title)
    expect(page).to have_css("#{topic_field} .selected-name", text: missing_topic.relative_url)
    editor.save_category
    expect(editor).to have_no_pending_changes
    page.refresh
    editor.edit_link(missing_topic.title)
    expect(page).to have_css("#{topic_field} .selected-name", text: missing_topic.relative_url)
    expect(page).to have_field(with: missing_topic.title)
  end

  it "adds all missing topics to the chosen section when the category is saved" do
    editor.visit_doc_index_tab(category)
    click_button(I18n.t("js.documentation.setup.add_all"))
    within(".d-modal") do
      select(
        "Reference",
        from:
          I18n.t(
            "js.documentation.category_settings.sidebar_structure_editor.unindexed_topics.section_field",
          ),
      )
      expect(page).to have_no_css(".d-modal__body h3")
      expect(page).to have_css("ul > li", exact_text: missing_topic.title)
      expect(page).to have_no_content(indexed_topic.title)
      click_button(I18n.t("js.documentation.organize.apply"))
    end
    expect(editor).to have_link_in_section(missing_topic.title, "Reference")
    editor.within_saved_index(category) do
      expect(editor).to have_link_order([indexed_topic.title, "External reference"])
    end
    editor.save_category
    expect(editor).to have_no_pending_changes
    page.refresh
    expect(editor).to have_link_order(
      [indexed_topic.title, "External reference", missing_topic.title],
    )
    expect(editor).to have_link_in_section(missing_topic.title, "Reference")
    expect(editor).to have_no_section_title(
      I18n.t("js.documentation.category_settings.sidebar_structure_editor.all_topics_section"),
    )
  end

  it "suggests All topics when the sidebar has no sections" do
    category.documentation_index.sidebar_sections.destroy_all
    editor.visit_doc_index_tab(category)
    all_topics =
      I18n.t("js.documentation.category_settings.sidebar_structure_editor.all_topics_section")
    click_button(I18n.t("js.documentation.setup.add_all"))
    within(".d-modal") do
      expect(page).to have_css(
        "h3",
        exact_text: "#{all_topics} #{I18n.t("js.documentation.organize.new_section")}",
      )
      expect(page).to have_no_select(
        I18n.t(
          "js.documentation.category_settings.sidebar_structure_editor.unindexed_topics.section_field",
        ),
      )
      click_button(I18n.t("js.documentation.organize.apply"))
    end
    expect(editor).to have_link_in_section(
      indexed_topic.title,
      I18n.t("js.documentation.category_settings.sidebar_structure_editor.all_topics_section"),
    )
    expect(editor).to have_link_in_section(
      missing_topic.title,
      I18n.t("js.documentation.category_settings.sidebar_structure_editor.all_topics_section"),
    )
  end

  context "when a private subcategory contains documentation topics" do
    fab!(:group)
    fab!(:private_subcategory) do
      Fabricate(:private_category, parent_category: category, group: group)
    end
    fab!(:private_topic) do
      Fabricate(:topic_with_op, category: private_subcategory, title: "Private integration guide")
    end

    it "excludes private topics from the bulk picker even for an admin" do
      editor.visit_doc_index_tab(category)
      find(".doc-category-index-editor__review-topics").click
      form = PageObjects::Components::FormKit.new(".doc-category-unindexed-topics .form-kit")
      form.field("include_subcategories").toggle

      expect(page).to have_css(
        ".doc-category-unindexed-topics [data-topic-id='#{subcategory_topic.id}']",
      )
      expect(page).to have_no_css(
        ".doc-category-unindexed-topics [data-topic-id='#{private_topic.id}']",
      )
    end

    it "blocks private topic IDs when adding and private topic URLs when replacing" do
      editor.visit_doc_index_tab(category)
      editor.toggle_section_add_menu("Start here")
      within(".section-add-menu-content") do
        click_button(
          I18n.t("js.documentation.category_settings.sidebar_structure_editor.add_menu.topic"),
          exact: true,
        )
      end
      chooser =
        PageObjects::Components::SelectKit.new(
          ".doc-category-index-editor__inline-topic-chooser .topic-chooser",
        )
      chooser.search(private_topic.id.to_s)
      expect(page).to have_css(".doc-category-index-editor__inline-topic-chooser .no-content")

      chooser.search(missing_topic.id.to_s)
      chooser.select_row_by_value(missing_topic.id)
      topic_field = ".doc-category-index-editor__link-edit-row .topic-chooser"
      replacement = PageObjects::Components::SelectKit.new(topic_field)
      expect(page).to have_css("#{topic_field} .selected-name", text: missing_topic.relative_url)
      expect(page).to have_field(with: missing_topic.title)

      editor.edit_link(indexed_topic.title)
      expect(page).to have_css("#{topic_field} .selected-name", text: indexed_topic.relative_url)
      replacement.expand
      replacement.search(private_topic.relative_url)
      expect(page).to have_css("#{topic_field} .no-content")
      expect(page).to have_no_css(
        ".doc-category-index-editor__link-label",
        text: private_topic.title,
      )
    end
  end

  it "opens the subcategory scope when only a child has missing topics" do
    category.documentation_index.sidebar_sections.first.sidebar_links.create!(
      topic: missing_topic,
      position: 1,
    )
    editor.visit_doc_index_tab(category)
    expect(page).to have_button(
      I18n.t(
        "js.documentation.category_settings.sidebar_structure_editor.unindexed_topics.review_subcategories",
      ),
    )
    expect(page).to have_no_button(I18n.t("js.documentation.setup.add_all"))
    editor.toggle_section_add_menu("Start here")
    find(".doc-category-index-editor__review-section-topics").click
    form = PageObjects::Components::FormKit.new(".doc-category-unindexed-topics .form-kit")
    expect(form.field("include_subcategories").value).to eq(true)
    expect(page).to have_css(
      ".doc-category-unindexed-topics [data-topic-id='#{subcategory_topic.id}']",
    )
    find(".doc-category-unindexed-topics .d-modal-cancel").click
    click_button(
      I18n.t(
        "js.documentation.category_settings.sidebar_structure_editor.unindexed_topics.review_subcategories",
      ),
    )
    expect(page).to have_css(
      ".doc-category-unindexed-topics [data-topic-id='#{subcategory_topic.id}']",
    )
  end

  it "reviews truly missing topics without changing the draft on cancel" do
    editor.visit_doc_index_tab(category)

    expect(page).to have_css(
      ".doc-category-index-editor__missing-topics",
      text:
        I18n.t(
          "js.documentation.category_settings.sidebar_structure_editor.unindexed_topics.count",
          count: 1,
        ),
    )
    find(".doc-category-index-editor__review-topics").click

    expect(page).to have_css(".doc-category-unindexed-topics [data-topic-id='#{missing_topic.id}']")
    expect(page).to have_no_css(
      ".doc-category-unindexed-topics [data-topic-id='#{indexed_topic.id}']",
    )
    expect(page).to have_no_css(
      ".doc-category-unindexed-topics [data-topic-id='#{category.topic_id}']",
    )
    expect(page).to have_no_css(
      ".doc-category-unindexed-topics [data-topic-id='#{subcategory_topic.id}']",
    )

    find(".doc-category-unindexed-topics .d-modal-cancel").click

    expect(page).to have_no_css(".doc-category-unindexed-topics")
    expect(editor).to have_no_pending_changes
    expect(page).to have_css(
      ".doc-category-index-editor__link-label",
      text: indexed_topic.title,
      count: 1,
    )
  end

  it "keeps the sections in place when adding and removing a reviewed topic" do
    resize_window(width: 768) do
      editor.visit_doc_index_tab(category)
      review = find(".doc-category-index-editor__review-topics")
      sections = find(".doc-category-index-editor__sections")
      start = sections.evaluate_script("this.offsetTop")
      review.click
      PageObjects::Components::FormKit
        .new(".doc-category-unindexed-topics .form-kit")
        .field("topic_#{missing_topic.id}")
        .check
      find(".doc-category-unindexed-topics__add").click

      expect(page).to have_no_css(".doc-category-unindexed-topics")
      expect(page).to have_css(
        ".doc-category-index-editor__link-label",
        text: missing_topic.title,
        count: 1,
      )
      expect(page).to have_no_css(".doc-category-index-editor__link.--duplicate")
      expect(page).to have_no_button(
        I18n.t(
          "js.documentation.category_settings.sidebar_structure_editor.unindexed_topics.review",
        ),
      )
      expect(sections.evaluate_script("this.offsetTop")).to eq(start)

      expect(page).to have_css(
        ".fk-d-default-toast__message",
        text:
          I18n.t(
            "js.documentation.category_settings.sidebar_structure_editor.unindexed_topics.added",
            count: 1,
            section: "Reference",
          ),
      )
      expect(page).to have_no_css(".fk-d-default-toast__actions")

      click_button(I18n.t("js.reorder.remove", label: missing_topic.title), exact: true)

      expect(page).to have_no_css(
        ".doc-category-index-editor__link-label",
        text: missing_topic.title,
      )
      expect(page).to have_css(
        ".doc-category-index-editor__missing-topics",
        text:
          I18n.t(
            "js.documentation.category_settings.sidebar_structure_editor.unindexed_topics.count",
            count: 1,
          ),
      )
      expect(sections.evaluate_script("this.offsetTop")).to eq(start)
    end
  end

  it "reviews missing topics from a section without duplicating other sections" do
    editor.visit_doc_index_tab(category)
    within all(".doc-category-index-editor__section").last do
      find(".section-add-menu-trigger").click
    end
    find(
      "button",
      text:
        I18n.t("js.documentation.category_settings.sidebar_structure_editor.add_missing_topics"),
      exact_text: true,
    ).click

    expect(page).to have_css(".doc-category-unindexed-topics [data-topic-id='#{missing_topic.id}']")
    expect(page).to have_no_css(
      ".doc-category-unindexed-topics [data-topic-id='#{indexed_topic.id}']",
    )
    expect(find(".doc-category-unindexed-topics")).to have_button("Reference", exact: true)
    PageObjects::Components::FormKit
      .new(".doc-category-unindexed-topics .form-kit")
      .field("topic_#{missing_topic.id}")
      .check
    find(".doc-category-unindexed-topics__add").click

    within all(".doc-category-index-editor__section").last do
      expect(page).to have_css(".doc-category-index-editor__link-label", text: missing_topic.title)
    end
    expect(page).to have_css(
      ".doc-category-index-editor__link-label",
      text: indexed_topic.title,
      count: 1,
    )
    expect(page).to have_no_css(".doc-category-index-editor__link.--duplicate")
  end

  it "keeps the advisory and review available with a long external draft link" do
    editor.visit_doc_index_tab(category)
    editor.add_manual_link(
      title: "Tracked external reference",
      url: "https://example.com/?tracking=#{"x" * 2200}",
    )

    expect(page).to have_css(
      ".doc-category-index-editor__missing-topics",
      text:
        I18n.t(
          "js.documentation.category_settings.sidebar_structure_editor.unindexed_topics.count",
          count: 1,
        ),
    )
    find(".doc-category-index-editor__review-topics").click

    expect(page).to have_css(".doc-category-unindexed-topics [data-topic-id='#{missing_topic.id}']")
    expect(page).to have_no_css(".doc-category-unindexed-topics .alert-error")
  end

  it "can create a new destination without changing existing sections" do
    editor.visit_doc_index_tab(category)
    find(".doc-category-index-editor__review-topics").click
    form = PageObjects::Components::FormKit.new(".doc-category-unindexed-topics .form-kit")
    form.field("section_id").select("new")
    form.field("topic_#{missing_topic.id}").check
    find(".doc-category-unindexed-topics__add").click

    expect(editor).to have_section_title(
      I18n.t("js.documentation.category_settings.sidebar_structure_editor.all_topics_section"),
    )
    expect(page).to have_css(
      ".doc-category-index-editor__link-label",
      text: indexed_topic.title,
      count: 1,
    )
    expect(page).to have_css(
      ".doc-category-index-editor__link-label",
      text: missing_topic.title,
      count: 1,
    )
    editor.save_category
    expect(editor).to have_no_pending_changes

    page.refresh

    expect(editor).to have_section_title("Start here")
    expect(editor).to have_section_title("Reference")
    expect(editor).to have_section_title(
      I18n.t("js.documentation.category_settings.sidebar_structure_editor.all_topics_section"),
    )
    expect(page).to have_css(
      ".doc-category-index-editor__link-label",
      text: missing_topic.title,
      count: 1,
    )
  end

  it "includes subcategories on request and persists additions only after saving the category" do
    editor.visit_doc_index_tab(category)
    find(".doc-category-index-editor__review-topics").click
    form = PageObjects::Components::FormKit.new(".doc-category-unindexed-topics .form-kit")
    form.field("include_subcategories").toggle

    expect(page).to have_css(
      ".doc-category-unindexed-topics [data-topic-id='#{subcategory_topic.id}']",
    )
    form.field("topic_#{subcategory_topic.id}").check
    find(".doc-category-unindexed-topics__add").click
    expect(Documentation::SidebarLink.exists?(topic_id: subcategory_topic.id)).to eq(false)

    editor.save_category
    expect(editor).to have_no_pending_changes

    page.refresh

    expect(page).to have_css(
      ".doc-category-index-editor__link-label",
      text: subcategory_topic.title,
      count: 1,
    )
    expect(page).to have_css(
      ".doc-category-index-editor__link-label",
      text: indexed_topic.title,
      count: 1,
    )
  end
end
