# frozen_string_literal: true

describe "Doc Category Index Editor | batch mode" do
  fab!(:admin)
  fab!(:category, :documentation_category)

  fab!(:index) do
    Fabricate(
      :documentation_index,
      category: category,
      index_topic_id: Documentation::Index::INDEX_TOPIC_ID_DIRECT,
    )
  end

  fab!(:guides) do
    Fabricate(:documentation_sidebar_section, index: index, title: "Guides", position: 0)
  end

  fab!(:first_link) do
    Fabricate(
      :documentation_sidebar_link,
      sidebar_section: guides,
      title: "First",
      href: "/first",
      position: 0,
    )
  end

  fab!(:second_link) do
    Fabricate(
      :documentation_sidebar_link,
      sidebar_section: guides,
      title: "Second",
      href: "/second",
      position: 1,
    )
  end

  let(:editor) { PageObjects::Components::DocIndexEditor.new }

  let(:below) do
    { x: 40, y: find(editor.link_selector("Second")).evaluate_script("this.clientHeight - 4") }
  end

  before do
    SiteSetting.documentation_enabled = true
    SiteSetting.documentation_index_editor = true
    SiteSetting.enable_simplified_category_creation = true
    sign_in(admin)

    editor.visit_doc_index_tab(category)
    expect(editor).to have_editor
    expect(editor.link_labels).to eq(%w[First Second])
  end

  context "when dropping a selection into an empty section" do
    before do
      editor.add_section(title: "Spare")
      editor.toggle_batch_mode
      expect(editor).to have_batch_bar
    end

    it "moves a selection using the keyboard and returns focus to the toolbar" do
      editor.select_link("First")
      editor.select_link("Second")
      trigger = find_button(I18n.t("js.documentation.move_selection.title"))
      trigger.send_keys(:enter)
      within(".d-modal") do
        expect(page).to have_select(
          I18n.t("js.documentation.move_selection.destination"),
          selected: "Spare",
        )
        expect(page).to have_select(
          I18n.t("js.documentation.move_selection.position"),
          selected: I18n.t("js.documentation.move_selection.end"),
        )
        find_button(I18n.t("js.documentation.move_selection.move")).send_keys(:enter)
      end
      expect(editor.links_in_section("Spare")).to eq(%w[First Second])
      expect(page).to have_css(
        ".doc-category-index-editor__batch-bar button:focus",
        text: I18n.t("js.documentation.move_selection.title"),
      )
      editor.save_category
      expect(editor).to have_no_pending_changes
      expect(index.sidebar_sections.find_by!(title: "Spare").sidebar_links.pluck(:title)).to eq(
        %w[First Second],
      )
    end

    it "can position a selection inside its current section" do
      editor.select_link("Second")
      click_button(I18n.t("js.documentation.move_selection.title"))
      within(".d-modal") do
        select("Spare", from: I18n.t("js.documentation.move_selection.destination"))
        select("Guides", from: I18n.t("js.documentation.move_selection.destination"))
        expect(page).to have_select(
          I18n.t("js.documentation.move_selection.position"),
          selected: I18n.t("js.documentation.move_selection.before", item: "First"),
        )
        click_button(I18n.t("js.documentation.move_selection.move"))
      end
      expect(editor.links_in_section("Guides")).to eq(%w[Second First])
    end

    it "moves every selected link into the section" do
      editor.select_link("First")
      editor.select_link("Second")
      expect(editor).to have_batch_selection_count(2)

      drag_and_drop(source: editor.batch_drag_handle, target: editor.section_body_selector("Spare"))

      expect(editor.links_in_section("Spare")).to eq(%w[First Second])
      expect(editor.links_in_section("Guides")).to be_empty
    end
  end

  context "when saving with a selection open" do
    before do
      editor.toggle_batch_mode
      expect(editor).to have_batch_bar
    end

    it "leaves no selection behind in the bar or the rows" do
      editor.select_link("First")
      expect(editor).to have_batch_selection_count(1)
      expect(editor).to have_checked_link("First")

      drag_and_drop(
        source: editor.batch_drag_handle,
        target: editor.link_selector("Second"),
        target_position: below,
      )
      expect(editor).to have_link_order(%w[Second First])

      editor.save_category
      expect(editor).to have_no_pending_changes

      expect(editor).to have_link_order(%w[Second First])
      expect(editor).to have_no_batch_bar
      editor.toggle_batch_mode
      expect(editor).to have_unchecked_link("First")
      expect(editor).to have_no_batch_selection
    end
  end
end
