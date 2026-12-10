# frozen_string_literal: true

describe "Doc Category Index Editor" do
  fab!(:admin)
  fab!(:category, :documentation_category)
  fab!(:topic_1) { Fabricate(:topic, category: category, title: "Alpha topic for testing") }
  fab!(:post_1) { Fabricate(:post, topic: topic_1) }

  let(:editor) { PageObjects::Components::DocIndexEditor.new }

  before do
    SiteSetting.documentation_enabled = true
    SiteSetting.documentation_index_editor = true
    SiteSetting.enable_simplified_category_creation = true
    sign_in(admin)
  end

  context "with the advanced settings toggle" do
    let(:category_page) { PageObjects::Pages::Category.new }

    it "shows the Documentation tab without advanced settings when the source is disabled" do
      category_page.visit_general(category)

      expect(page).to have_css(".edit-category-documentation")
      expect(page).to have_no_css(".edit-category-security")
    end

    it "hides the Documentation tab for a category with an existing index and no Documentation type" do
      discussion = Fabricate(:category_with_definition)
      Fabricate(:documentation_index, category: discussion, index_topic_id: -1)

      category_page.visit_settings(discussion)

      expect(page).to have_no_css(".edit-category-documentation")
    end

    it "keeps the selected tab visible after disabling its index" do
      index = Fabricate(:documentation_index, category: category, index_topic_id: -1)
      section = Fabricate(:documentation_sidebar_section, index: index)
      Fabricate(
        :documentation_sidebar_link,
        sidebar_section: section,
        href: "https://example.com/docs",
      )
      category_page.visit_general(category)
      find(".edit-category-documentation a").click
      expect(page).to have_css(".edit-category-security")
      category_page.toggle_advanced_settings
      expect(page).to have_no_css(".edit-category-security")

      editor.switch_to_mode("mode_none")
      editor.save_category
      expect(editor).to have_no_pending_changes

      expect(page).to have_css(".edit-category-documentation.active")
      expect(page).to have_css(".edit-category-general")
      expect(editor).to have_none_help
    end

    shared_examples "a documentation index without advanced settings" do |index_mode|
      it "shows a #{index_mode == :topic ? "topic-based" : "visual"} doc index without advanced settings" do
        Documentation::Index.create!(
          category: category,
          index_topic_id:
            index_mode == :topic ? topic_1.id : Documentation::Index::INDEX_TOPIC_ID_DIRECT,
        )
        category_page.visit_general(category)

        expect(page).to have_no_css(".edit-category-security")
        find(".edit-category-documentation a").click

        expect(page).to have_css(".doc-category-index-tab")
        expect(page).to have_css(".edit-category-security")
        expect(page).to have_css(".edit-category-documentation", count: 1)

        category_page.toggle_advanced_settings

        expect(page).to have_current_path("/c/#{category.slug}/edit/documentation")
        expect(page).to have_css(".doc-category-index-tab")
        expect(page).to have_no_css(".edit-category-security")

        page.refresh

        expect(page).to have_css(".doc-category-index-tab")
        expect(page).to have_css(".edit-category-security")
      end
    end

    include_examples "a documentation index without advanced settings", :direct
    include_examples "a documentation index without advanced settings", :topic
  end

  context "when the index editor setting is disabled" do
    before { SiteSetting.documentation_index_editor = false }

    it "hides the doc index tab even with an existing index and advanced settings enabled" do
      Fabricate(:documentation_index, category: category, index_topic_id: -1)
      category_page = PageObjects::Pages::Category.new
      category_page.visit_general(category)

      expect(page).to have_no_css(".edit-category-documentation")

      category_page.toggle_advanced_settings

      expect(page).to have_css(".edit-category-security")
      expect(page).to have_no_css(".edit-category-documentation")
    end

    it "keeps the editor hidden on a direct visit to the Documentation tab" do
      Documentation::Index.create!(
        category: category,
        index_topic_id: Documentation::Index::INDEX_TOPIC_ID_DIRECT,
      )

      visit "/c/#{category.slug}/edit/documentation"
      expect(editor).to have_no_editor
    end
  end

  context "with editor mode" do
    def inline_edges(element)
      element.evaluate_script(
        "[this.getBoundingClientRect().left, this.getBoundingClientRect().right]",
      )
    end

    it "resets a custom title in its field and follows the topic title after saving" do
      index = Fabricate(:documentation_index, category: category, index_topic_id: -1)
      section = Fabricate(:documentation_sidebar_section, index: index, title: "Guides")
      section.sidebar_links.create!(
        topic: topic_1,
        href: topic_1.relative_url,
        title: "Quick start",
        position: 0,
      )
      section.sidebar_links.create!(href: "/reference", title: "Reference", position: 1)
      editor.visit_doc_index_tab(category)

      editor.edit_link("Reference")
      expect(page).to have_no_button(
        I18n.t("js.documentation.category_settings.sidebar_structure_editor.reset_title"),
      )
      click_button(I18n.t("js.reorder.remove", label: "Reference"))
      expect(page).to have_no_button(I18n.t("js.reorder.remove", label: "Reference"))

      editor.edit_link("Quick start")
      click_button(
        I18n.t("js.documentation.category_settings.sidebar_structure_editor.reset_title"),
      )
      expect(page).to have_field(with: topic_1.title)
      expect(page).to have_css(".doc-category-index-editor__link-title:focus")
      expect(page).to have_no_css(".doc-category-index-editor__item-badge")
      expect(editor).to have_pending_changes
      editor.within_saved_index(category) do
        expect(editor).to have_link_order(["Quick start", "Reference"])
      end
      topic_1.update!(title: "Updated installation guide")
      editor.save_category
      expect(editor).to have_no_pending_changes
      page.refresh

      expect(page).to have_no_button(I18n.t("js.reorder.remove", label: "Reference"))
      editor.edit_link("Updated installation guide")
      expect(page).to have_button(I18n.t("js.reorder.remove", label: topic_1.title))
      expect(page).to have_no_button(
        I18n.t("js.documentation.category_settings.sidebar_structure_editor.reset_title"),
      )
    end

    it "aligns topic rows and their controls with the section title on desktop and mobile" do
      index = Fabricate(:documentation_index, category: category, index_topic_id: -1)
      section = Fabricate(:documentation_sidebar_section, index: index, title: "Guides")
      Fabricate(
        :documentation_sidebar_link,
        sidebar_section: section,
        topic: topic_1,
        href: topic_1.relative_url,
        title: "Quick start",
      )
      editor.visit_doc_index_tab(category)

      row = find(".doc-category-index-editor__link")
      title = find(".doc-category-index-editor__section-title")
      expect(row).to have_css(
        ".doc-category-index-editor__item-badge",
        text: I18n.t("js.documentation.category_settings.sidebar_structure_editor.custom_title"),
      )

      [1280, 375, 320].each do |width|
        resize_window(width:) do
          card = row.find(".doc-category-index-editor__link-card")
          panel = row.find(".doc-category-index-editor__link-content")
          panel_width = panel.evaluate_script("this.getBoundingClientRect().width")
          expect(panel).to match_style(
            "border-top-width" => "1px",
            "border-top-color" => "rgba(0, 0, 0, 0)",
          )
          title_edges = inline_edges(title)
          expect(page.evaluate_script("document.documentElement.scrollWidth")).to be <= width
          height = title.style("height")
          grip_edges = inline_edges(find(".doc-category-index-editor__move-section"))
          grip = row.find(".doc-category-index-editor__drag-handle")
          expect(row).to match_style(height)
          expect(card).to match_style(height)
          expect(grip).to match_style(height)
          expect(inline_edges(grip)).to eq(grip_edges)
          remove = card.find_button(I18n.t("js.reorder.remove", label: "Quick start"))
          card_edges = inline_edges(card)
          remove_edges = inline_edges(remove)
          expect(card_edges).to eq(title_edges)
          expect(remove_edges).to eq(
            inline_edges(find_button(I18n.t("js.reorder.remove", label: "Guides"))),
          )
          expect(remove_edges.first).to be > card_edges.first
          expect(remove_edges.last).to be < card_edges.last

          editor.edit_link("Quick start")
          field = row.find(".doc-category-index-editor__link-title")
          expect(panel.evaluate_script("this.getBoundingClientRect().width")).to eq(panel_width)
          expect(panel).to match_style("border-top-style" => "solid", "border-top-width" => "1px")
          expect(panel).to match_style(title.style("background-color"))
          expect(panel.style("padding-top")["padding-top"].to_f).to be_positive
          expect(inline_edges(field)).to eq(card_edges)
          expect(
            inline_edges(row.find_button(I18n.t("js.reorder.remove", label: "Quick start"))),
          ).to eq(remove_edges)
          expect(
            inline_edges(
              row.find_button(
                I18n.t("js.documentation.category_settings.sidebar_structure_editor.reset_title"),
              ),
            ).last,
          ).to be <= remove_edges.first
          expect(inline_edges(grip)).to eq(grip_edges)
          picker = row.find(".topic-chooser .select-kit-header")
          expect(inline_edges(picker)).to eq(card_edges)
          field.send_keys(:escape)
          expect(row).to have_css(".doc-category-index-editor__edit-link:focus")

          %i[enter space].each do |key|
            row.find_button(
              I18n.t(
                "js.documentation.category_settings.sidebar_structure_editor.edit_link_title",
                title: "Quick start",
              ),
            ).send_keys(key)
            expect(row).to have_css(".doc-category-index-editor__link-title:focus")
            row.find(".doc-category-index-editor__link-title").send_keys(:escape)
          end

          click_button(
            I18n.t("js.documentation.category_settings.sidebar_structure_editor.add_menu.label"),
            exact: true,
          )
          within(".section-add-menu-content") do
            click_button(
              I18n.t("js.documentation.category_settings.sidebar_structure_editor.add_menu.topic"),
              exact: true,
            )
          end
          chooser = find(".doc-category-index-editor__inline-topic-chooser")
          picker = chooser.find(".select-kit-header")
          expect(inline_edges(picker)).to eq(title_edges)
          chooser.find(".filter-input:focus").send_keys(:escape)
          chooser.find_button(I18n.t("js.cancel")).click
        end
      end
    end

    it "collapses on an outside click and lets the same click open the next link" do
      editor.visit_doc_index_tab(category).switch_to_mode("mode_direct")
      editor.add_section(title: "Guides")
      editor.add_manual_link(title: "Install", url: "/install")
      editor.add_manual_link(title: "Configure", url: "/configure")

      editor.edit_link("Install")
      field = find(".doc-category-index-editor__link-title")
      field.fill_in(with: "Installation")
      panel = find(".doc-category-index-editor__link-content.--editing")
      panel.click(x: 2, y: 2)
      expect(panel).to have_css(".doc-category-index-editor__link-title")
      expect(field.value).to eq("Installation")
      panel.find(".doc-category-index-editor__link-url").click
      expect(panel).to have_css(".doc-category-index-editor__link-url:focus")

      editor.edit_link("Configure")
      expect(find(".doc-category-index-editor__link-title").value).to eq("Configure")
      expect(page).to have_button(
        I18n.t(
          "js.documentation.category_settings.sidebar_structure_editor.edit_link_title",
          title: "Installation",
        ),
      )

      find(".doc-category-index-editor__section").click(x: 2, y: 2)
      expect(page).to have_no_css(".doc-category-index-editor__link-title")
      expect(page).to have_button(
        I18n.t(
          "js.documentation.category_settings.sidebar_structure_editor.edit_link_title",
          title: "Configure",
        ),
      )
      expect(editor).to have_pending_changes
    end

    it "aligns subsection borders, title fields, remove buttons, and grips at every depth" do
      editor.visit_doc_index_tab(category).switch_to_mode("mode_direct")
      editor.add_section(title: "Guides")
      parent = find(".doc-category-index-editor__section")
      border = parent.style("border-top-color", "border-top-style", "border-top-width")

      parent.click_button(
        I18n.t("js.documentation.category_settings.sidebar_structure_editor.add_menu.label"),
        exact: true,
      )
      within(".section-add-menu-content") do
        click_button(
          I18n.t("js.documentation.category_settings.sidebar_structure_editor.add_menu.subsection"),
        )
      end
      within(parent) do
        find_field(
          I18n.t(
            "js.documentation.category_settings.sidebar_structure_editor.section_title_placeholder",
          ),
          with: "",
        ).fill_in(with: "Setup")
      end

      child = parent.find(".doc-category-index-editor__section")
      child.click_button(
        I18n.t("js.documentation.category_settings.sidebar_structure_editor.add_menu.label"),
        exact: true,
      )
      within(".section-add-menu-content") do
        click_button(
          I18n.t("js.documentation.category_settings.sidebar_structure_editor.add_menu.subsection"),
        )
      end
      within(child) do
        find_field(
          I18n.t(
            "js.documentation.category_settings.sidebar_structure_editor.section_title_placeholder",
          ),
          with: "",
        ).fill_in(with: "Linux")
      end
      grandchild = child.find(".doc-category-index-editor__section")
      expect(border["border-top-style"]).to eq("solid")
      expect(border["border-top-color"]).not_to eq("rgba(0, 0, 0, 0)")
      expect(parent).to match_style(border)
      expect([child, grandchild]).to all(match_style(border))
      expect([child, grandchild]).to all(match_style(parent.style("background-color")))

      [1280, 375, 320].each do |width|
        resize_window(width:) do
          sections = [parent, child, grandchild]
          section_end = inline_edges(parent).last
          title_end =
            inline_edges(
              parent.find_field(
                I18n.t(
                  "js.documentation.category_settings.sidebar_structure_editor.section_title_placeholder",
                ),
                with: "Guides",
              ),
            ).last
          parent_header = parent.find(":scope > .doc-category-index-editor__section-header")
          grip_edges =
            inline_edges(parent_header.find_button(I18n.t("js.reorder.handle", label: "Guides")))
          remove_edges =
            inline_edges(parent_header.find_button(I18n.t("js.reorder.remove", label: "Guides")))
          sections.each_with_index do |section, level|
            header = section.find(":scope > .doc-category-index-editor__section-header")
            input =
              header.find_field(
                I18n.t(
                  "js.documentation.category_settings.sidebar_structure_editor.section_title_placeholder",
                ),
              )
            expect(header.all(":scope > button")).to all(match_style(input.style("height")))
            expect(
              inline_edges(header.find_button(I18n.t("js.reorder.remove", label: input.value))),
            ).to eq(remove_edges)
            expect(remove_edges.last).to be < title_end
            expect(inline_edges(section).last).to eq(section_end)
            expect(inline_edges(input).last).to eq(title_end)
            expect(
              inline_edges(header.find_button(I18n.t("js.reorder.handle", label: input.value))),
            ).to eq(grip_edges)

            body = section.find(":scope > .doc-category-index-editor__section-body")
            actions = body.find(":scope > .doc-category-index-editor__section-actions")
            add =
              actions.find_button(
                I18n.t(
                  "js.documentation.category_settings.sidebar_structure_editor.add_menu.label",
                ),
                exact: true,
              )
            leading_edge = inline_edges(input).first
            expect(inline_edges(add).first).to eq(leading_edge)
            if (subsection = sections[level + 1])
              expect(inline_edges(subsection).first).to eq(leading_edge)
            else
              drop_target = body.find(".doc-category-index-editor__link-list.--empty-drop-target")
              gap =
                add.evaluate_script("this.getBoundingClientRect().top") -
                  input.evaluate_script("this.getBoundingClientRect().bottom")
              expect(gap).to eq(drop_target.evaluate_script("this.getBoundingClientRect().height"))
            end
          end
        end
      end
    end

    it "confirms removal of a subsection and its contents before staging the change" do
      index = Fabricate(:documentation_index, category: category, index_topic_id: -1)
      guides = index.sidebar_sections.create!(title: "Guides", position: 0)
      setup = index.sidebar_sections.create!(title: "Setup", parent_section: guides, position: 0)
      linux = index.sidebar_sections.create!(title: "Linux", parent_section: setup, position: 0)
      linux.sidebar_links.create!(topic: topic_1, href: topic_1.relative_url, position: 0)
      editor.visit_doc_index_tab(category)
      dialog = PageObjects::Components::Dialog.new

      click_button(I18n.t("js.reorder.remove", label: setup.title))
      expect(dialog).to have_content(
        I18n.t(
          "js.documentation.category_settings.sidebar_structure_editor.confirm_remove_section",
        ),
      )
      dialog.click_no
      expect(editor).to have_link_in_section(topic_1.title, "Linux")
      expect(editor).to have_no_pending_changes

      click_button(I18n.t("js.reorder.remove", label: setup.title))
      dialog.click_danger
      expect(editor).to have_no_section_title("Setup")
      expect(editor).to have_no_section_title("Linux")
      expect(editor).to have_section_title("Guides")
      expect(editor).to have_pending_changes
      editor.within_saved_index(category) do
        expect(editor).to have_section_order(%w[Guides Setup Linux])
        expect(editor).to have_link_in_section(topic_1.title, "Linux")
      end
      editor.save_category
      expect(editor).to have_no_pending_changes
      page.refresh
      expect(editor).to have_section_order(["Guides"])
      expect(editor).to have_links_in_section("Guides", count: 0)
      PageObjects::Pages::Category.new.visit(category)
      expect(PageObjects::Components::TopicList.new).to have_topic(topic_1)
    end

    it "keeps batch actions and topic rows aligned in narrow subsections" do
      index = Fabricate(:documentation_index, category: category, index_topic_id: -1)
      guides = index.sidebar_sections.create!(title: "Guides", position: 0)
      setup = index.sidebar_sections.create!(title: "Setup", parent_section: guides, position: 0)
      setup.sidebar_links.create!(topic: topic_1, href: topic_1.relative_url, position: 0)
      editor.visit_doc_index_tab(category)

      [1280, 420, 320].each do |width|
        resize_window(width:) do
          root_grip = find_button(I18n.t("js.reorder.handle", label: "Guides"))
          grip_edges = inline_edges(root_grip)
          section = find(".doc-category-index-editor__section[aria-label='Setup']")
          expect(inline_edges(section.find(".doc-category-index-editor__drag-handle"))).to eq(
            grip_edges,
          )
          editor.toggle_batch_mode
          editor.select_link(topic_1.title)
          batch_grip = find(editor.batch_drag_handle)
          count = find(".doc-category-index-editor__batch-count")
          count_start, count_end = inline_edges(count)
          gap = count_start - inline_edges(batch_grip).last
          expect(gap).to be_positive
          expect(
            inline_edges(
              find_button(
                I18n.t("js.documentation.category_settings.sidebar_structure_editor.batch_delete"),
              ),
            ).first - count_end,
          ).to eq(gap)
          expect(batch_grip.evaluate_script("this.getBoundingClientRect().top")).to be <=
            count.evaluate_script("this.getBoundingClientRect().top")
          expect(batch_grip.evaluate_script("this.getBoundingClientRect().bottom")).to be >=
            count.evaluate_script("this.getBoundingClientRect().bottom")
          title =
            section.find_field(
              I18n.t(
                "js.documentation.category_settings.sidebar_structure_editor.section_title_placeholder",
              ),
            )
          card = section.find(".doc-category-index-editor__link-card")
          expect(inline_edges(card)).to eq(inline_edges(title))
          expect(inline_edges(title).last).to eq(
            inline_edges(
              find_field(
                I18n.t(
                  "js.documentation.category_settings.sidebar_structure_editor.section_title_placeholder",
                ),
                with: "Guides",
              ),
            ).last,
          )
          expect(page.evaluate_script("document.documentElement.scrollWidth")).to be <= width

          action =
            section.find(".doc-category-index-editor__batch-section-actions button", match: :first)
          if width < 1280
            expect(inline_edges(action).first).to eq(inline_edges(title).first)
            expect(action.evaluate_script("this.getBoundingClientRect().top")).to be >=
              title.evaluate_script("this.getBoundingClientRect().bottom")
          else
            expect(action.evaluate_script("this.getBoundingClientRect().top")).to eq(
              title.evaluate_script("this.getBoundingClientRect().top"),
            )
          end
          editor.select_section("Guides")
          parent = find(:css, "[role='group'][aria-label='Guides'].--selected")
          border_width =
            parent.style("border-inline-end-width").fetch("border-inline-end-width").to_f
          expect(border_width).to be_positive
          expect(section).to match_style("border-inline-end-width" => "0px")
          expect(inline_edges(section).last).to eq(inline_edges(parent).last - border_width)
          click_button(
            I18n.t("js.documentation.category_settings.sidebar_structure_editor.batch_close"),
          )
        end
      end
    end

    it "saves the current title and URL directly from the floating save bar" do
      sidebar = PageObjects::Components::NavigationMenu::Sidebar.new
      editor.visit_doc_index_tab(category).switch_to_mode("mode_direct")
      editor.add_section(title: "Guides").add_manual_link(title: "Old link", url: "/old")
      expect(sidebar).to have_section_link("Old link", href: "/old")
      editor.save_category
      expect(editor).to have_no_pending_changes

      editor.rename_section("Guides", to: "Reference")
      editor.edit_link("Old link")
      find(".doc-category-index-editor__link-title").fill_in(with: "API")
      find(".doc-category-index-editor__link-url").fill_in(with: "/api")
      expect(sidebar).to have_section_link("API", href: "/api")
      editor.save_category
      expect(editor).to have_no_pending_changes
      page.refresh

      expect(editor).to have_section_title("Reference")
      expect(editor).to have_link_in_section("API", "Reference")
      expect(sidebar).to have_section_link("API", href: "/api")
      editor.edit_link("API")
      expect(page).to have_field(with: "/api")
    end

    it "saves doc-index sections atomically with the category via Save Category" do
      editor.visit_doc_index_tab(category).switch_to_mode("mode_direct")
      expect(editor).to have_editor

      editor.add_section(title: "My Section").add_manual_link(
        title: "My Link",
        url: "https://example.com",
      )

      editor.save_category
      expect(editor).to have_no_pending_changes

      index = Documentation::Index.find_by(category_id: category.id)
      expect(index).to be_present
      expect(index.sidebar_sections.count).to eq(1)
      expect(index.sidebar_sections.first.title).to eq("My Section")
      expect(index.sidebar_sections.first.sidebar_links.count).to eq(1)
      expect(index.sidebar_sections.first.sidebar_links.first.title).to eq("My Link")
    end

    it "preserves saved doc-index state across tab switches" do
      editor.visit_doc_index_tab(category).switch_to_mode("mode_direct")
      expect(editor).to have_editor

      editor.add_section(title: "Persistent Section").add_manual_link(
        title: "Persistent Link",
        url: "https://example.com/persistent",
      )
      editor.save_category
      expect(editor).to have_no_pending_changes

      editor.switch_to_general_tab
      expect(editor).to have_no_editor

      editor.switch_to_doc_index_tab
      expect(editor).to have_editor
      expect(editor).to have_section_title("Persistent Section")
    end
  end

  context "with first section empty title" do
    it "focuses the optional title field when adding the first section" do
      editor.visit_doc_index_tab(category).switch_to_mode("mode_direct")
      editor.add_section_without_title
      expect(page).to have_css(
        "input.doc-category-index-editor__section-title:focus:placeholder-shown",
      )
      expect(editor).to have_no_section_validation_error
    end

    it "saves a first section with empty title via Save Category" do
      editor.visit_doc_index_tab(category).switch_to_mode("mode_direct")
      expect(editor).to have_editor

      editor.add_section_without_title
      editor.add_manual_link(title: "My Link", url: "https://example.com")

      editor.save_category
      expect(editor).to have_no_pending_changes

      index = Documentation::Index.find_by(category_id: category.id)
      expect(index).to be_present
      expect(index.sidebar_sections.count).to eq(1)
      expect(index.sidebar_sections.first.title).to eq("")
      expect(index.sidebar_sections.first.sidebar_links.first.title).to eq("My Link")
    end

    it "saves a named section before any topics are added" do
      editor.visit_doc_index_tab(category).switch_to_mode("mode_direct")
      editor.add_section(title: "Getting started")
      editor.save_category
      expect(editor).to have_no_pending_changes
      page.refresh
      expect(editor).to have_section_order(["Getting started"])
      expect(editor).to have_links_in_section("Getting started", count: 0)
    end
  end

  context "with index topic mode" do
    def switch_to_topic_mode_and_select_topic
      editor.visit_doc_index_tab(category).switch_to_mode("mode_topic")
      expect(editor).to have_topic_mode
      editor.select_index_topic(topic_1)
    end

    it "displays the selected topic in the TopicChooser after picking one" do
      switch_to_topic_mode_and_select_topic
      expect(editor).to have_selected_topic(topic_1)
      expect(editor).to have_save_banner
    end

    it "saves the category with the selected index topic" do
      switch_to_topic_mode_and_select_topic
      expect(editor).to have_selected_topic(topic_1)

      editor.save_category
      expect(editor).to have_no_pending_changes

      index = Documentation::Index.find_by(category_id: category.id)
      expect(index).to be_present
      expect(index.index_topic_id).to eq(topic_1.id)
    end
  end

  context "when switching to disabled mode" do
    it "clears doc-index when switching to disabled mode and saving" do
      editor.visit_doc_index_tab(category).switch_to_mode("mode_direct")
      expect(editor).to have_editor

      editor.add_section(title: "To Be Deleted").add_manual_link(
        title: "Delete Me",
        url: "https://example.com/delete",
      )

      editor.save_category
      expect(editor).to have_no_pending_changes

      index = Documentation::Index.find_by(category_id: category.id)
      expect(index).to be_present

      editor.switch_to_mode("mode_none")
      expect(editor).to have_none_help
      expect(index.reload).to be_mode_direct

      editor.save_category
      expect(editor).to have_no_pending_changes

      expect(Documentation::Index.find_by(category_id: category.id)).to be_nil
    end
  end
end
