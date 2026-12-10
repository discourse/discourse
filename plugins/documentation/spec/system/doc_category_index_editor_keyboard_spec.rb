# frozen_string_literal: true

describe "Doc Category Index Editor | keyboard reordering" do
  fab!(:admin)
  fab!(:category, :documentation_category)

  let(:editor) { PageObjects::Components::DocIndexEditor.new }

  before do
    SiteSetting.documentation_enabled = true
    SiteSetting.documentation_index_editor = true
    SiteSetting.enable_simplified_category_creation = true
    sign_in(admin)
  end

  context "with two links in one section" do
    before do
      editor.visit_doc_index_tab(category)
      editor.switch_to_mode("mode_direct")
      editor.add_section(title: "Guides")
      editor.add_manual_link(title: "First", url: "/first")
      editor.add_manual_link(title: "Second", url: "/second")
    end

    it "moves a link down" do
      expect(editor.link_labels).to eq(%w[First Second])

      editor.move_link("First", :down)

      expect(editor).to have_link_order(%w[Second First])
    end

    it "moves a link back up" do
      editor.move_link("Second", :up)

      expect(editor).to have_link_order(%w[Second First])
    end

    it "offers a single step for each of two links" do
      { "First" => "down", "Second" => "up" }.each do |link, direction|
        editor.link_row(link).open_menu
        expect(page).to have_css(".d-reorderable-list__move-item", count: 1)
        expect(page).to have_css(".d-reorderable-list__move-item.--#{direction}")
        send_keys(:escape)
      end
    end
  end

  context "with links across two sections" do
    before do
      editor.visit_doc_index_tab(category)
      editor.switch_to_mode("mode_direct")
      editor.add_section(title: "Guides")
      editor.add_manual_link(title: "First", url: "/first")
      editor.add_section(title: "Reference")
      editor.add_manual_link(title: "Second", url: "/second")
    end

    it "keeps directional moves inside the current section" do
      { "First" => :down, "Second" => :up }.each do |link, direction|
        editor.link_row(link).open_menu
        expect(page).to have_css(".d-reorderable-list__move-item.--list", count: 1)
        expect(page).to have_no_css(".d-reorderable-list__move-item:not(.--list)")
        find('[role="menuitem"]:focus').send_keys([:alt, direction])
      end
      expect(editor.links_in_section("Guides")).to eq(["First"])
      expect(editor.links_in_section("Reference")).to eq(["Second"])
    end

    it "sends a link to a named section and keeps focus on it" do
      editor.move_link_to_section("First", "Reference")

      expect(editor).to have_links_in_section("Guides", count: 0)
      expect(editor.links_in_section("Reference")).to eq(%w[Second First])
      expect(editor).to have_focused_move_button("First")
    end

    it "reorders the sections themselves" do
      expect(editor).to have_section_order(%w[Guides Reference])

      editor.move_section("Guides", :down)

      expect(editor).to have_section_order(%w[Reference Guides])
    end

    it "keeps a moved link with its section" do
      editor.move_section("Reference", :up)

      expect(editor).to have_section_order(%w[Reference Guides])
      expect(editor.links_in_section("Reference")).to eq(%w[Second])
      expect(editor.links_in_section("Guides")).to eq(%w[First])
    end
  end

  context "with a nested section" do
    before do
      Documentation::IndexSaver.call(
        params: {
          category_id: category.id,
          sections: [
            {
              title: "Guides",
              items: [
                { type: "link", title: "Pages", href: "/pages" },
                {
                  type: "section",
                  title: "Docs",
                  items: [
                    { type: "link", title: "Create a doc", href: "/create-doc" },
                    {
                      type: "section",
                      title: "Sidebar",
                      links: [{ title: "Sidebar items", href: "/sidebar-items" }],
                    },
                  ],
                },
              ],
            },
          ],
        },
      )
      editor.visit_doc_index_tab(category)
    end

    it "uses the sidebar heading capitalization for section title inputs" do
      input =
        find_field(
          I18n.t(
            "js.documentation.category_settings.sidebar_structure_editor.section_title_placeholder",
          ),
          with: "Guides",
        )
      heading =
        find(
          '[data-section-name="discourse-docs-sidebar__guides"] > .sidebar-section-header-wrapper .sidebar-section-header-text',
        )
      expect(input).to match_style("text-transform" => "uppercase")
      expect(heading).to match_style("text-transform" => "uppercase")

      page.execute_script(
        'document.documentElement.style.setProperty("--d-sidebar-header-text-transform", "none")',
      )
      expect(input).to match_style("text-transform" => "none")
      expect(heading).to match_style("text-transform" => "none")
      expect(input.value).to eq("Guides")
    end

    it "previews the published sidebar hierarchy and restores it when edits are discarded" do
      nested_link =
        '.sidebar-sections .sidebar-section-nested .sidebar-section-nested a[href="/sidebar-items"]'
      sidebar = PageObjects::Components::NavigationMenu::Sidebar.new
      expect(page).to have_css(nested_link, text: "Sidebar items")

      editor.rename_section("Sidebar", to: "Reference")
      section_prefix =
        "discourse-docs-sidebar__guides/discourse-docs-sidebar__docs/discourse-docs-sidebar__"
      expect(sidebar).to have_section("#{section_prefix}reference")
      editor.within_saved_index(category) do
        expect(sidebar).to have_section("#{section_prefix}sidebar")
        expect(sidebar).to have_no_section("#{section_prefix}reference")
      end

      PageObjects::Components::DFloatingControlBar.new.click_discard
      expect(sidebar).to have_section("#{section_prefix}sidebar")
      expect(sidebar).to have_no_section("#{section_prefix}reference")

      editor.switch_to_general_tab
      expect(sidebar).to have_no_section("discourse-docs-sidebar__guides")

      visit(category.url)
      expect(sidebar).to have_section("#{section_prefix}sidebar")
      expect(sidebar).to have_no_section("#{section_prefix}reference")
      expect(page).to have_css(nested_link, text: "Sidebar items")
    end

    it "aligns each section's links and its child chevron with the heading text" do
      sections = all(".discourse-docs-sidebar-panel .sidebar-section-wrapper", count: 3)
      sections.each do |section|
        heading =
          section.find(":scope > .sidebar-section-header-wrapper .sidebar-section-header-text")
        column = heading.evaluate_script("this.getBoundingClientRect().left")
        contents = section.find(":scope > .sidebar-section-content")
        link =
          contents.find(":scope > .sidebar-section-link-wrapper .sidebar-section-link-content-text")
        expect(link.evaluate_script("this.getBoundingClientRect().left")).to be_within(1).of(column)

        contents
          .all(":scope > .sidebar-section-nested", minimum: 0)
          .each do |child|
            caret =
              child.find(
                ":scope > .sidebar-section-wrapper > .sidebar-section-header-wrapper .sidebar-section-header-caret svg",
              )
            expect(caret.evaluate_script("this.getBoundingClientRect().left")).to be_within(1).of(
              column,
            )
          end
      end
    end

    it "moves a subsection out and back under a named parent, then saves the tree" do
      sidebar = editor.section_selector("Sidebar")
      root_sidebar = ".doc-category-index-editor__sections > #{sidebar}"
      editor.section_row("Sidebar").open_menu
      find(
        '[role="menuitem"]',
        exact_text: I18n.t("js.documentation.category_settings.sidebar_structure_editor.top_level"),
      ).click
      expect(page).to have_css(root_sidebar)
      expect(page).to have_css("#{root_sidebar} .doc-category-index-editor__move-section:focus")

      editor.section_row("Sidebar").open_menu
      find(".d-reorderable-list__move-item.--list", exact_text: "Guides").send_keys(:down)
      within(".d-reorderable-list__destinations[aria-label='Guides']") do
        find('[role="menuitem"]:focus', exact_text: "Docs").send_keys(:enter)
      end

      docs_sidebar = "#{editor.section_selector("Docs")} #{sidebar}"
      expect(page).to have_css(docs_sidebar)
      editor.save_category
      expect(editor).to have_no_pending_changes
      editor.visit_doc_index_tab(category)
      expect(page).to have_css(docs_sidebar)
      expect(editor).to have_link_order(["Pages", "Create a doc", "Sidebar items"])
    end
  end
end
