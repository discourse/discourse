# frozen_string_literal: true

describe "Custom sidebar sections" do
  fab!(:user)
  fab!(:admin)
  let(:section_modal) { PageObjects::Modals::SidebarSectionForm.new }
  let(:sidebar) { PageObjects::Components::NavigationMenu::Sidebar.new }

  before { user.user_option.update!(external_links_in_new_tab: true) }

  it "allows the user to create sections with different link formats and `/` path" do
    SiteSetting.top_menu = "read|posted|latest"
    sign_in user
    visit("/latest")

    sidebar.click_add_section_button
    section_modal.fill_name("My section")
    section_modal.fill_link("Home", "/")
    section_modal.save

    expect(sidebar).to have_section("My section")
    expect(sidebar).to have_section_link("Home", href: "/")

    sidebar.click_section_link("Home")
    expect(page).to have_css("#navigation-bar .active a[href='/read']")

    sidebar.click_add_section_button
    section_modal.fill_name("Preferences section")
    section_modal.fill_link("My preferences", "/my/preferences")
    section_modal.save

    expect(section_modal).to be_closed
    expect(sidebar).to have_section("Preferences section")
    expect(sidebar).to have_section_link("My preferences", target: "_self")

    sidebar.click_add_section_button
    section_modal.fill_name("Published page section")
    section_modal.fill_link("Published Page", "/pub/test")
    section_modal.save

    expect(section_modal).to be_closed
    expect(sidebar).to have_section("Published page section")
    expect(sidebar).to have_section_link("Published Page", target: "_self")

    sidebar.click_add_section_button

    expect(section_modal).to be_visible
    expect(section_modal).to have_disabled_save
    expect(sidebar.custom_section_modal_title).to have_content("Add custom section")

    section_modal.fill_name("External link section")
    section_modal.fill_link("Discourse Homepage", "https://discourse.org")
    expect(section_modal).to have_enabled_save
    section_modal.save

    expect(section_modal).to be_closed
    expect(sidebar).to have_section("External link section")
    expect(sidebar).to have_section_link(
      "Discourse Homepage",
      href: "https://discourse.org",
      target: "_blank",
    )

    sidebar.click_add_section_button
    expect(section_modal).to be_visible
    expect(section_modal).to have_disabled_save
    expect(sidebar.custom_section_modal_title).to have_content("Add custom section")
    section_modal.fill_name("Anchor section")
    section_modal.fill_link("Faq", "/faq#anchor")
    section_modal.save

    expect(section_modal).to be_closed
    expect(sidebar).to have_section("Anchor section")
    expect(sidebar).to have_section_link("Faq", target: "_self", href: "/faq#anchor")

    sidebar.click_add_section_button
    expect(section_modal).to be_visible
    expect(section_modal).to have_disabled_save
    expect(sidebar.custom_section_modal_title).to have_content("Add custom section")
    section_modal.fill_name("Query section")
    section_modal.fill_link("Faq", "/faq?a=b")
    section_modal.save

    expect(section_modal).to be_closed
    expect(sidebar).to have_section("Query section")
    expect(sidebar).to have_section_link("Faq", target: "_self", href: "/faq?a=b")

    sidebar.click_add_section_button
    expect(section_modal).to be_visible
    expect(section_modal).to have_disabled_save
    expect(sidebar.custom_section_modal_title).to have_content("Add custom section")
    section_modal.fill_name("Heading section")
    section_modal.fill_link("Faq", "/faq#someheading")
    section_modal.save

    expect(section_modal).to be_closed
    expect(sidebar).to have_section("Heading section")
    expect(sidebar).to have_section_link("Faq", target: "_self", href: "/faq#someheading")
  end

  it "prioritizes exact url matches, hides public section editing from regular users, navigates legacy tag links, and collapses unicode sections" do
    SiteSetting.tagging_enabled = true
    category = Fabricate(:category)
    tag = Fabricate(:tag)
    Fabricate(:topic, category: category, tags: [tag])

    community_section = SidebarSection.find_by(section_type: "community")
    sidebar_url = Fabricate(:sidebar_url, name: "Topics", value: "/latest")
    sidebar_url_2 =
      Fabricate(:sidebar_url, name: "Sorted latest", value: "/latest?ascending=true&order=posts")
    Fabricate(:sidebar_section_link, sidebar_section: community_section, linkable: sidebar_url)
    Fabricate(:sidebar_section_link, sidebar_section: community_section, linkable: sidebar_url_2)

    public_section = Fabricate(:sidebar_section, title: "Public section", public: true)
    Fabricate(
      :sidebar_section_link,
      sidebar_section: public_section,
      linkable: Fabricate(:sidebar_url, name: "Public Tags", value: "/tags"),
    )

    tag_section = Fabricate(:sidebar_section, title: "Tag links", user: user)
    Fabricate(
      :sidebar_section_link,
      sidebar_section: tag_section,
      linkable:
        Fabricate(
          :sidebar_url,
          name: "Tagged",
          value: "/tags/c/#{category.slug}/#{category.id}/#{tag.name}?status=closed",
        ),
    )

    unicode_section_1 = Fabricate(:sidebar_section, title: "談話", user: user)
    Fabricate(
      :sidebar_section_link,
      sidebar_section: unicode_section_1,
      linkable: Fabricate(:sidebar_url, name: "Sidebar Latest", value: "/latest"),
    )
    unicode_section_2 = Fabricate(:sidebar_section, title: "趣", user: user)
    Fabricate(
      :sidebar_section_link,
      sidebar_section: unicode_section_2,
      linkable: Fabricate(:sidebar_url, name: "Sidebar Categories", value: "/categories"),
    )

    sign_in user

    visit("/latest?ascending=true&order=posts")
    expect(sidebar).to have_exact_url_match_link("Sorted latest")
    expect(sidebar).to have_no_active_links
    expect(sidebar).to have_no_exact_url_match_link("everything")

    visit("/latest")
    expect(sidebar).to have_active_link("everything")
    expect(sidebar).to have_no_exact_url_match_link("Sorted latest")

    expect(sidebar).to have_section("Public section")
    find(".sidebar-section[data-section-name='public-section']").hover
    expect(page).not_to have_css(
      ".sidebar-section[data-section-name='public-section'] button.sidebar-section-header-button",
    )
    expect(page).not_to have_css(
      ".sidebar-section[data-section-name='public-section'] .d-icon-globe",
    )

    expect(sidebar).to have_section_expanded("談話")
    expect(sidebar).to have_section_expanded("趣")

    sidebar.click_section_header("談話")
    expect(sidebar).to have_section_collapsed("談話")
    expect(sidebar).to have_section_expanded("趣")

    sidebar.click_section_header("趣")
    expect(sidebar).to have_section_collapsed("談話")
    expect(sidebar).to have_section_collapsed("趣")

    sidebar.click_section_header("談話")
    expect(sidebar).to have_section_expanded("談話")
    expect(sidebar).to have_section_collapsed("趣")

    sidebar.click_section_header("趣")
    expect(sidebar).to have_section_expanded("談話")
    expect(sidebar).to have_section_expanded("趣")

    sidebar.click_section_link("Tagged")
    expect(page).to have_current_path(
      "/tags/c/#{category.slug}/#{category.id}/#{tag.slug}/#{tag.id}?status=closed",
    )
  end

  it "lets users validate, create, edit, reorder, and delete custom sections" do
    reorder_section = Fabricate(:sidebar_section, title: "Reorder section", user: user)
    Fabricate(:sidebar_url, name: "Sidebar Tags", value: "/tags").tap do |url|
      Fabricate(:sidebar_section_link, sidebar_section: reorder_section, linkable: url)
    end
    Fabricate(:sidebar_url, name: "Sidebar Categories", value: "/categories").tap do |url|
      Fabricate(:sidebar_section_link, sidebar_section: reorder_section, linkable: url)
    end
    Fabricate(:sidebar_url, name: "Sidebar Latest", value: "/latest").tap do |url|
      Fabricate(:sidebar_section_link, sidebar_section: reorder_section, linkable: url)
    end

    sign_in user
    visit("/latest")

    sidebar.click_add_section_button
    expect(section_modal).to be_visible
    expect(section_modal).to have_disabled_save
    expect(section_modal).to have_section_links_label
    expect(sidebar.custom_section_modal_title).to have_content("Add custom section")
    section_modal.close
    expect(section_modal).to be_closed

    is_focused = page.evaluate_script("document.activeElement.classList.contains('add-section')")
    expect(is_focused).to be true

    sidebar.click_add_section_button
    section_modal.fill_name("A" * (SidebarSection::MAX_TITLE_LENGTH + 1))
    section_modal.fill_link("B" * (SidebarUrl::MAX_NAME_LENGTH + 1), "https:")

    expect(page.find(".title.warning")).to have_content("Title must be shorter than 30 characters")
    expect(page.find(".name.warning")).to have_content("Name must be shorter than 80 characters")
    expect(page.find(".value.warning")).to have_content("Format is invalid")

    section_modal.fill_name("")
    section_modal.fill_link("", "")
    expect(page.find(".title.warning")).to have_content("Title cannot be blank")
    expect(page.find(".name.warning")).to have_content("Name cannot be blank")
    expect(page.find(".value.warning")).to have_content("Link cannot be blank")
    expect(section_modal).to have_disabled_save

    sidebar.click_add_link_button
    expect(
      page.evaluate_script(
        "document.activeElement.classList.contains('d-icon-grid-picker-trigger')",
      ),
    ).to be true

    picker = section_modal.first_link_icon_picker
    picker.expand.type_filter("globe")
    expect(picker.filter_input.value).to eq("globe")
    expect(picker).to have_icon("globe")
    picker.select_icon("globe")
    section_modal.close
    expect(section_modal).to be_closed

    sidebar.click_add_section_button
    section_modal.fill_name("My section")
    section_modal.fill_link("My Tags", "/tags")
    expect(section_modal).to have_enabled_save
    section_modal.save

    expect(section_modal).to be_closed
    expect(sidebar).to have_section("My section")
    expect(sidebar).to have_section_link("My Tags")

    expect(sidebar.primary_section_links("reorder-section")).to eq(
      ["Sidebar Tags", "Sidebar Categories", "Sidebar Latest"],
    )

    sidebar.edit_custom_section("Reorder section")
    expect(find("#discourse-modal-title")).to have_content("Edit custom section")

    tags_link = find(".draggable[data-link-name='Sidebar Tags']")
    latest_link = find(".draggable[data-link-name='Sidebar Latest']")
    tags_link.drag_to(latest_link, delay: 0.4)
    section_modal.save
    expect(section_modal).to be_closed

    expect(sidebar.primary_section_links("reorder-section")).to eq(
      ["Sidebar Categories", "Sidebar Tags", "Sidebar Latest"],
    )

    sidebar.edit_custom_section("Reorder section")
    section_modal.fill_name("Edited section")
    section_modal.fill_link("Edited Categories", "/categories")
    section_modal.remove_last_link
    section_modal.save

    expect(sidebar).to have_section("Edited section")
    expect(sidebar).to have_section_link("Edited Categories")
    expect(sidebar).to have_no_section_link("Sidebar Latest")

    sidebar.edit_custom_section("Edited section")
    section_modal.delete
    expect(section_modal).to have_text("Are you sure you want to delete this section?")
    section_modal.confirm_delete

    expect(sidebar).to have_no_section("Edited section")
  end

  # TODO (ui-kit-reorderable-list-cleanup) fold these over the examples above
  # once the change ships.
  context "when enable_new_reordering_controls is enabled" do
    before { SiteSetting.enable_new_reordering_controls = true }

    it "lets the user select text in link fields and reorder links via drag and keyboard" do
      sidebar_section = Fabricate(:sidebar_section, title: "My section", user: user)

      ["Sidebar Tags", "Sidebar Categories", "Sidebar Latest"].each do |name|
        Fabricate(:sidebar_url, name: name, value: "/#{name.parameterize}").tap do |sidebar_url|
          Fabricate(:sidebar_section_link, sidebar_section: sidebar_section, linkable: sidebar_url)
        end
      end

      sign_in user
      visit("/latest")

      expect(sidebar.primary_section_links("my-section")).to eq(
        ["Sidebar Tags", "Sidebar Categories", "Sidebar Latest"],
      )

      sidebar.edit_custom_section("My section")

      # The row is a drag source, and a `draggable` element turns a press-drag into
      # a drag rather than a selection. These rows are a form: the name and URL are
      # text inputs whose contents a user edits and copies, so only the grip may be
      # draggable.
      #
      # A selection inside a form control does not appear in `window.getSelection`,
      # so this reads the input's own selection range.
      url_field = ".sidebar-section-form-link input[name='link-url']"
      # Leftwards and well past the field's edge: the press lands at its centre,
      # which for a short value is beyond the end of the text, so a short sweep
      # crosses no characters and would fail whether or not selection works. A
      # drag running off the edge still selects back to the start.
      drag_with_pointer(from: url_field, by: { x: -400 })
      expect(
        page.evaluate_script(
          "(() => { const i = document.querySelector(\"#{url_field}\"); " \
            "return i.selectionEnd - i.selectionStart; })()",
        ),
      ).to be > 0

      drag_and_drop(
        source: ".sidebar-section-form-link:has(.draggable[data-link-name='Sidebar Tags'])",
        # Press the grip, not the row centre: the centre is a text input, and a
        # text-selection drag stalls after dragstart.
        source_position: {
          x: 16,
          y: 20,
        },
        target: ".sidebar-section-form-link:has(.draggable[data-link-name='Sidebar Categories'])",
        target_position: {
          x: 100,
          y: 55,
        },
      )
      try_until_success do
        expect(section_modal.link_names).to eq(
          ["Sidebar Categories", "Sidebar Tags", "Sidebar Latest"],
        )
      end
      section_modal.save
      expect(section_modal).to be_closed

      try_until_success do
        expect(sidebar.primary_section_links("my-section")).to eq(
          ["Sidebar Categories", "Sidebar Tags", "Sidebar Latest"],
        )
      end

      sidebar.edit_custom_section("My section")

      # Asserted before the move: without it, a run where the order already matched
      # would pass whether or not the arrow did anything.
      expect(section_modal.link_names).to eq(
        ["Sidebar Categories", "Sidebar Tags", "Sidebar Latest"],
      )

      section_modal.move_link_down("Sidebar Categories")
      try_until_success do
        expect(section_modal.link_names).to eq(
          ["Sidebar Tags", "Sidebar Categories", "Sidebar Latest"],
        )
      end

      # Focus is where the keyboard path lives or dies: the row moves in the DOM
      # under the pressed control, and a lost focus makes a second press
      # impossible.
      expect(section_modal.focused_link_name).to eq("Sidebar Categories")

      # So the second press goes through whatever holds focus, not through another
      # lookup by name, which would pass even if focus had been dropped.
      section_modal.press_focused_link_move_down
      try_until_success do
        expect(section_modal.link_names).to eq(
          ["Sidebar Tags", "Sidebar Latest", "Sidebar Categories"],
        )
      end

      section_modal.save
      expect(section_modal).to be_closed

      try_until_success do
        expect(sidebar.primary_section_links("my-section")).to eq(
          ["Sidebar Tags", "Sidebar Latest", "Sidebar Categories"],
        )
      end
    end

    it "offers both the drag handle and the arrows on mobile", mobile: true do
      sidebar_section = Fabricate(:sidebar_section, title: "My section", user: user)

      Fabricate(:sidebar_url, name: "Sidebar Tags", value: "/tags").tap do |sidebar_url|
        Fabricate(:sidebar_section_link, sidebar_section: sidebar_section, linkable: sidebar_url)
      end

      Fabricate(:sidebar_url, name: "Sidebar Categories", value: "/categories").tap do |sidebar_url|
        Fabricate(:sidebar_section_link, sidebar_section: sidebar_section, linkable: sidebar_url)
      end

      sign_in user
      visit("/latest")

      sidebar.open_on_mobile
      sidebar.edit_custom_section("My section")

      # The handle renders on every viewport now that the drag begins on the grip
      # rather than anywhere on the row, so a press meant to scroll still scrolls.
      expect(page).to have_css(".sidebar-section-form-link .draggable")

      # Neither path substitutes for the other: the menu behind the handle is the
      # only route without a drag, and the drag is the only route without a
      # keyboard.
      section_modal.move_link_down("Sidebar Tags")

      try_until_success do
        expect(section_modal.link_names).to eq(["Sidebar Categories", "Sidebar Tags"])
      end
    end
  end

  it "reorders links in the sidebar and splits a link into a new section with drag and drop" do
    sidebar_section = Fabricate(:sidebar_section, title: "My section", user: user)
    Fabricate(:sidebar_url, name: "Sidebar Tags", value: "/tags").tap do |sidebar_url|
      Fabricate(:sidebar_section_link, sidebar_section: sidebar_section, linkable: sidebar_url)
    end
    Fabricate(:sidebar_url, name: "Sidebar Categories", value: "/categories").tap do |sidebar_url|
      Fabricate(:sidebar_section_link, sidebar_section: sidebar_section, linkable: sidebar_url)
    end

    sign_in user
    visit("/latest")

    rows = "[data-section-name='my-section'] li[data-sidebar-custom-link]"
    expect(page).to have_css("#{rows}[data-drag-source]", count: 2)
    # The row drags as a registered source, so its anchor must not drag too.
    # Checked on the rendered value: the binding only works as a real boolean.
    expect(page).to have_css("#{rows} a[draggable='false']", count: 2)

    # Dropped below the target row's midpoint: its exact center sits on the
    # boundary the insertion index is measured against.
    drag_and_drop(
      source: "#{rows}:first-child",
      target: "#{rows}:last-child",
      target_position: {
        x: 30,
        y: 26,
      },
    )

    expect(page).to have_css("#{rows}:first-child [data-link-name='Sidebar Categories']")
    expect(sidebar.primary_section_links("my-section")).to eq(
      ["Sidebar Categories", "Sidebar Tags"],
    )

    # The browser refuses a drop whose effect mismatches the row's `effectAllowed`,
    # with no `drop` event. A synthetic drag cannot see that, so this must be real.
    drag_and_hold(
      from: "#{rows}:first-child",
      over: ".sidebar-sections",
      to: ".sidebar-link-drop-target",
    ) { expect(page).to have_css(".sidebar-link-drop-target:not(.is-arming)") }

    expect(page).to have_css(".sidebar-section-form-modal")
    expect(find("input[name='link-name']").value).to eq("Sidebar Categories")

    find("input[name='section-name']").fill_in(with: "Split out")
    find("#save-section").click

    expect(page).to have_css("[data-section-name='split-out']")
    expect(sidebar.primary_section_links("split-out")).to eq(["Sidebar Categories"])
    expect(sidebar.primary_section_links("my-section")).to eq(["Sidebar Tags"])
  end

  it "does not make sidebar links draggable on mobile", mobile: true do
    sidebar_section = Fabricate(:sidebar_section, title: "My section", user: user)
    Fabricate(:sidebar_url, name: "Sidebar Tags", value: "/tags").tap do |sidebar_url|
      Fabricate(:sidebar_section_link, sidebar_section: sidebar_section, linkable: sidebar_url)
    end

    sign_in user
    visit("/latest")
    sidebar.open_on_mobile

    rows = "[data-section-name='my-section'] li[data-sidebar-custom-link]"
    expect(page).to have_css(rows)
    expect(page).not_to have_css("#{rows}[data-drag-source]")
    # With no registered drag to make room for, the attribute is left off and
    # the anchor keeps the browser default.
    expect(page).not_to have_css("#{rows} a[draggable]")
  end

  it "allows admin to create, edit, make private, and delete public sections" do
    sign_in admin
    visit("/latest")
    sidebar.click_add_section_button

    section_modal.fill_name("Public section")
    section_modal.fill_link("Sidebar Tags", "/tags")
    section_modal.mark_as_public
    section_modal.save

    expect(sidebar).to have_section("Public section")
    expect(sidebar).to have_section_link("Sidebar Tags")
    expect(page).to have_css(".sidebar-section[data-section-name='public-section'] .d-icon-globe")

    sidebar.edit_custom_section("Public section")
    section_modal.fill_name("Edited public section")
    section_modal.save
    expect(section_modal).to have_text(
      "Changes will be visible to everyone on this site. Are you sure?",
    )
    section_modal.confirm_update
    expect(sidebar).to have_section("Edited public section")

    sidebar.edit_custom_section("Edited public section")
    section_modal.delete
    expect(section_modal).to have_text(
      "This section is visible to everyone, are you sure you want to delete it?",
    )
    section_modal.confirm_delete
    expect(sidebar).to have_no_section("Edited public section")

    sidebar.click_add_section_button
    section_modal.fill_name("Public to private")
    section_modal.fill_link("Sidebar Tags", "/tags")
    section_modal.mark_as_public
    section_modal.save
    expect(section_modal).to be_closed

    sidebar.edit_custom_section("Public to private")
    section_modal.fill_name("Now private")
    section_modal.mark_as_public
    section_modal.save
    expect(section_modal).to have_text(
      "This section is visible to everyone. After the update, it will be visible only to you. Are you sure?",
    )
    section_modal.confirm_update

    expect(section_modal).to be_closed
    expect(sidebar).to have_section("Now private")
    expect(page).not_to have_css(".sidebar-section[data-section-name='now-private'] .d-icon-globe")
  end

  it "shows localized public custom sections to readers and loads source labels for admins" do
    SiteSetting.content_localization_enabled = true
    SiteSetting.content_localization_supported_locales = "ja"
    user.update!(locale: "ja")
    admin.update!(locale: "ja")
    sidebar_section =
      Fabricate(:sidebar_section, title: "Public section", public: true, locale: "en")
    Fabricate(:sidebar_section_localization, sidebar_section:, locale: "ja", title: "公開セクション")
    sidebar_url = Fabricate(:sidebar_url, name: "Sidebar Tags", value: "/tags", locale: "en")
    Fabricate(:sidebar_url_localization, sidebar_url:, locale: "ja", name: "タグ")
    Fabricate(:sidebar_section_link, sidebar_section:, linkable: sidebar_url)

    sign_in user
    visit("/latest")
    expect(page).to have_css(".sidebar-section-header", text: "公開セクション")
    expect(page).to have_css(".sidebar-section-link", text: "タグ")

    sign_in admin
    visit("/latest")
    expect(page).to have_css(".sidebar-section-header", text: "公開セクション")
    expect(page).to have_css(".sidebar-section-link", text: "タグ")

    sidebar.edit_custom_section("Public section")
    expect(section_modal).to have_section_name("Public section")
    expect(section_modal).to have_first_link_name("Sidebar Tags")
  end

  it "hides translation controls when no other language is available unless an existing translation exists" do
    SiteSetting.content_localization_enabled = true
    SiteSetting.content_localization_supported_locales = "en"
    SiteSetting.default_locale = "en"

    no_trans = Fabricate(:sidebar_section, title: "Docs", public: true, locale: "en")
    Fabricate(
      :sidebar_section_link,
      sidebar_section: no_trans,
      linkable: Fabricate(:sidebar_url, name: "Guide", value: "/guide", locale: "en"),
    )

    with_trans = Fabricate(:sidebar_section, title: "Legacy Docs", public: true, locale: "en")
    Fabricate(
      :sidebar_section_link,
      sidebar_section: with_trans,
      linkable: Fabricate(:sidebar_url, name: "Legacy Guide", value: "/legacy", locale: "en"),
    )
    Fabricate(
      :sidebar_section_localization,
      sidebar_section: with_trans,
      locale: "ja",
      title: "ドキュメント",
    )

    sign_in admin
    visit("/latest")

    sidebar.edit_custom_section("Docs")
    expect(section_modal).to have_no_source_language_control
    expect(section_modal).to have_no_localization_controls
    section_modal.close

    sidebar.edit_custom_section("Legacy Docs")
    section_modal.open_translations
    expect(section_modal).to have_translation_language("ja")
    expect(section_modal).to have_no_add_language
  end

  it "manages translation visibility, source languages, collisions, edits, clears, and removals" do
    SiteSetting.content_localization_enabled = true
    SiteSetting.default_locale = "en"
    SiteSetting.content_localization_supported_locales = "en|ja"

    public_en = Fabricate(:sidebar_section, title: "Public section", public: true, locale: "en")
    public_en_url = Fabricate(:sidebar_url, name: "Sidebar Tags", value: "/tags", locale: "en")
    Fabricate(:sidebar_section_link, sidebar_section: public_en, linkable: public_en_url)

    translated_public =
      Fabricate(:sidebar_section, title: "Translated section", public: true, locale: "en")
    Fabricate(
      :sidebar_section_localization,
      sidebar_section: translated_public,
      locale: "ja",
      title: "公開セクション",
    )
    translated_url = Fabricate(:sidebar_url, name: "Translated Tags", value: "/tags", locale: "en")
    Fabricate(:sidebar_url_localization, sidebar_url: translated_url, locale: "ja", name: "タグ")
    Fabricate(:sidebar_section_link, sidebar_section: translated_public, linkable: translated_url)

    public_ja = Fabricate(:sidebar_section, title: "Ja source", public: true, locale: "ja")
    Fabricate(
      :sidebar_section_link,
      sidebar_section: public_ja,
      linkable: Fabricate(:sidebar_url, name: "Ja Tags", value: "/tags", locale: "ja"),
    )

    collision = Fabricate(:sidebar_section, title: "Collision Docs", public: true, locale: "en")
    collision_url = Fabricate(:sidebar_url, name: "Guide", value: "/guide", locale: "en")
    Fabricate(:sidebar_section_link, sidebar_section: collision, linkable: collision_url)
    Fabricate(:sidebar_url_localization, sidebar_url: collision_url, locale: "ja", name: "ガイド")

    keep_link_locale =
      Fabricate(:sidebar_section, title: "Mixed Locale", public: true, locale: "en")
    mixed_url = Fabricate(:sidebar_url, name: "ガイド", value: "/guide", locale: "ja")
    Fabricate(:sidebar_section_link, sidebar_section: keep_link_locale, linkable: mixed_url)
    Fabricate(:sidebar_url_localization, sidebar_url: mixed_url, locale: "en", name: "Guide")

    draft_section =
      Fabricate(:sidebar_section, title: "Drafts", public: false, user: admin, locale: "en")
    scratch_url = Fabricate(:sidebar_url, name: "Scratch", value: "/scratch", locale: "en")
    Fabricate(:sidebar_section_link, sidebar_section: draft_section, linkable: scratch_url)

    sign_in admin
    visit("/latest")

    sidebar.click_community_section_more_button
    sidebar.click_customize_community_section_button
    expect(section_modal).to have_no_localization_controls
    section_modal.close

    sidebar.edit_custom_section("Public section")
    section_modal.open_translations
    section_modal.add_language("ja")
    expect(section_modal).to have_locale_option("ja")
    expect(section_modal).to have_no_locale_option(SiteSetting.default_locale)
    section_modal.close

    sidebar.edit_custom_section("Translated section")
    expect(section_modal).to have_localization_controls
    section_modal.mark_as_public
    expect(section_modal).to have_no_localization_controls
    section_modal.close

    sidebar.edit_custom_section("Ja source")
    expect(section_modal).to have_source_language("ja")
    section_modal.open_translations
    section_modal.add_language("en")
    expect(section_modal).to have_locale_option("en")
    expect(section_modal).to have_no_locale_option("ja")
    section_modal.close_translations
    section_modal.select_source_language("en")
    section_modal.open_translations
    section_modal.add_language("ja")
    expect(section_modal).to have_locale_option("ja")
    expect(section_modal).to have_no_locale_option("en")
    section_modal.close

    sidebar.edit_custom_section("Collision Docs")
    section_modal.open_translations
    expect(section_modal).to have_translation_row("ja", "Guide")
    section_modal.close_translations
    section_modal.select_source_language("ja")
    section_modal.open_translations
    expect(section_modal).to have_no_translation_language("ja")
    section_modal.close

    sidebar.edit_custom_section("Mixed Locale")
    section_modal.fill_name("Documentation")
    section_modal.save
    section_modal.confirm_update
    expect(section_modal).to be_closed
    expect(mixed_url.reload.locale).to eq("ja")
    expect(mixed_url.localizations.pluck(:locale, :name)).to eq([%w[en Guide]])

    sidebar.edit_custom_section("Drafts")
    section_modal.mark_as_public
    section_modal.open_translations
    section_modal.add_language("ja")
    expect(section_modal).to have_translation_row("ja", "Scratch")
    section_modal.fill_translation("ja", "Scratch", "スクラッチ")
    section_modal.save
    section_modal.confirm_update
    expect(section_modal).to be_closed
    expect(scratch_url.reload.localizations.pluck(:locale, :name)).to eq([%w[ja スクラッチ]])
  end

  it "edits, clears, removes, labels mixed groups, and prevents duplicate translation languages" do
    SiteSetting.content_localization_enabled = true
    SiteSetting.default_locale = "en"
    SiteSetting.content_localization_supported_locales = "en|hu|ja|fr"

    toggle_sec = Fabricate(:sidebar_section, title: "Toggle Docs", public: true, locale: "en")
    Fabricate(
      :sidebar_section_link,
      sidebar_section: toggle_sec,
      linkable: Fabricate(:sidebar_url, name: "Guide", value: "/guide", locale: "en"),
    )
    Fabricate(
      :sidebar_section_localization,
      sidebar_section: toggle_sec,
      locale: "fr",
      title: "Docs FR",
    )

    edit_sec = Fabricate(:sidebar_section, title: "Edit Docs", public: true, locale: "en")
    guide = Fabricate(:sidebar_url, name: "Guide", value: "/guide", locale: "en")
    api = Fabricate(:sidebar_url, name: "API", value: "/api", locale: "en")
    Fabricate(:sidebar_section_link, sidebar_section: edit_sec, linkable: guide)
    Fabricate(:sidebar_section_link, sidebar_section: edit_sec, linkable: api)

    label_sec = Fabricate(:sidebar_section, title: "Label Docs", public: true, locale: "en")
    guide_en = Fabricate(:sidebar_url, name: "Guide", value: "/guide", locale: "en")
    guide_ja = Fabricate(:sidebar_url, name: "ガイド v2", value: "/guide-2", locale: "ja")
    Fabricate(:sidebar_section_link, sidebar_section: label_sec, linkable: guide_en)
    Fabricate(:sidebar_section_link, sidebar_section: label_sec, linkable: guide_ja)
    Fabricate(:sidebar_url_localization, sidebar_url: guide_en, locale: "ja", name: "ガイド")
    Fabricate(:sidebar_url_localization, sidebar_url: guide_ja, locale: "en", name: "Guide v2")

    clear_sec = Fabricate(:sidebar_section, title: "Clear Docs", public: true, locale: "en")
    Fabricate(
      :sidebar_section_link,
      sidebar_section: clear_sec,
      linkable: Fabricate(:sidebar_url, name: "Guide", value: "/guide", locale: "en"),
    )
    Fabricate(
      :sidebar_section_localization,
      sidebar_section: clear_sec,
      locale: "fr",
      title: "Documentation",
    )

    remove_sec = Fabricate(:sidebar_section, title: "Remove Docs", public: true, locale: "en")
    remove_guide = Fabricate(:sidebar_url, name: "Guide", value: "/guide", locale: "en")
    Fabricate(:sidebar_section_link, sidebar_section: remove_sec, linkable: remove_guide)
    Fabricate(
      :sidebar_section_localization,
      sidebar_section: remove_sec,
      locale: "fr",
      title: "Documentation",
    )
    Fabricate(:sidebar_url_localization, sidebar_url: remove_guide, locale: "fr", name: "Guide FR")

    sign_in admin
    visit("/latest")

    sidebar.edit_custom_section("Toggle Docs")
    section_modal.select_source_language("fr")
    section_modal.select_source_language("en")
    section_modal.save
    section_modal.confirm_update
    expect(section_modal).to be_closed
    expect(toggle_sec.reload.localizations.pluck(:locale, :title)).to eq([["fr", "Docs FR"]])

    sidebar.edit_custom_section("Edit Docs")
    section_modal.open_translations
    section_modal.add_language("fr")
    section_modal.fill_translation("fr", "Edit Docs", "Documentation")
    section_modal.fill_translation("fr", "Guide", "Guide FR")
    section_modal.save
    section_modal.confirm_update
    expect(section_modal).to be_closed
    expect(edit_sec.reload.localizations.pluck(:locale, :title)).to eq([%w[fr Documentation]])
    expect(guide.reload.localizations.pluck(:locale, :name)).to eq([["fr", "Guide FR"]])
    expect(api.reload.localizations).to be_empty

    sidebar.edit_custom_section("Label Docs")
    section_modal.open_translations
    expect(section_modal).to have_translation_language("en")
    expect(section_modal).to have_selected_translation_language("en")
    expect(section_modal).to have_translation_row("en", "ガイド v2")
    expect(section_modal).to have_no_translation_row("en", "Guide")
    section_modal.close

    sidebar.edit_custom_section("Clear Docs")
    section_modal.open_translations
    section_modal.fill_translation("fr", "Clear Docs", "")
    section_modal.save
    expect(page).to have_css(
      ".dialog-body",
      text: I18n.t("js.sidebar.sections.custom.localizations.remove_cleared_confirm", count: 1),
    )
    section_modal.confirm_update
    expect(section_modal).to be_closed
    expect(clear_sec.reload.localizations).to be_empty

    sidebar.edit_custom_section("Remove Docs")
    section_modal.open_translations
    expect(section_modal).to have_translation_languages(1)
    section_modal.remove_language("fr")
    section_modal.confirm_dialog
    expect(section_modal).to have_translation_languages(0)
    section_modal.save
    section_modal.confirm_update
    expect(section_modal).to be_closed
    expect(remove_sec.reload.localizations).to be_empty
    expect(remove_guide.reload.localizations).to be_empty

    SiteSetting.content_localization_supported_locales = "en|zh_CN|ja"
    visit("/latest")
    sidebar.edit_custom_section("Clear Docs")
    section_modal.open_translations
    section_modal.add_language("zh_CN")
    section_modal.add_language("ja")
    expect(section_modal).to have_translation_languages(2)
    expect(section_modal).to have_disabled_translation_locale("zh_CN", "ja")
    expect(section_modal).to have_disabled_translation_locale("ja", "zh_CN")
    expect(section_modal).to have_no_add_language
  end

  context "with the new select controls" do
    with_select_controls(true)

    it "offers translation languages by each section's and link's own source language" do
      SiteSetting.content_localization_enabled = true
      SiteSetting.content_localization_supported_locales = "en|hu|ja|fr"
      SiteSetting.default_locale = "en"

      public_section =
        Fabricate(:sidebar_section, title: "Public section", public: true, locale: "ja")
      tags_url = Fabricate(:sidebar_url, name: "Sidebar Tags", value: "/tags", locale: "ja")
      Fabricate(:sidebar_section_link, sidebar_section: public_section, linkable: tags_url)

      docs = Fabricate(:sidebar_section, title: "Docs", public: true, locale: "en")
      docs_url = Fabricate(:sidebar_url, name: "Docs index", value: "/docs", locale: "en")
      Fabricate(:sidebar_section_link, sidebar_section: docs, linkable: docs_url)
      Fabricate(
        :sidebar_section_localization,
        sidebar_section: docs,
        locale: "fr",
        title: "Docs FR",
      )

      guides = Fabricate(:sidebar_section, title: "Guides", public: true, locale: "en")
      guide = Fabricate(:sidebar_url, name: "Guide", value: "/guide", locale: "en")
      guide_ja = Fabricate(:sidebar_url, name: "ガイド v2", value: "/guide-2", locale: "ja")
      Fabricate(:sidebar_section_link, sidebar_section: guides, linkable: guide)
      Fabricate(:sidebar_section_link, sidebar_section: guides, linkable: guide_ja)
      Fabricate(:sidebar_url_localization, sidebar_url: guide, locale: "ja", name: "ガイド")
      Fabricate(:sidebar_url_localization, sidebar_url: guide_ja, locale: "en", name: "Guide v2")

      sign_in admin
      visit("/latest")

      # The section's own source language is left out of its translation targets, not the site
      # default.
      sidebar.edit_custom_section("Public section")
      expect(section_modal).to have_source_language("ja")

      section_modal.open_translations
      section_modal.add_language("en")
      expect(section_modal).to have_locale_option("en")
      expect(section_modal).to have_no_locale_option("ja")

      section_modal.close_translations
      section_modal.select_source_language("en")
      section_modal.open_translations
      section_modal.add_language("ja")
      expect(section_modal).to have_locale_option("ja")
      expect(section_modal).to have_no_locale_option("en")
      section_modal.close

      # An existing translation survives the source language being toggled away and back.
      sidebar.edit_custom_section("Docs")
      section_modal.select_source_language("fr")
      section_modal.select_source_language("en")
      section_modal.save
      section_modal.confirm_update

      expect(section_modal).to be_closed
      expect(docs.reload.localizations.pluck(:locale, :title)).to eq([["fr", "Docs FR"]])

      # A group is labelled by its own language when a link has a different source.
      sidebar.edit_custom_section("Guides")
      section_modal.open_translations

      expect(section_modal).to have_translation_language("en")
      expect(section_modal).to have_selected_translation_language("en")
      expect(section_modal).to have_translation_row("en", "ガイド v2")
      expect(section_modal).to have_no_translation_row("en", "Guide")
    end
  end

  it "shows anonymous public sections" do
    sidebar_section = Fabricate(:sidebar_section, title: "Public section", public: true)
    sidebar_url_1 = Fabricate(:sidebar_url, name: "Sidebar Tags", value: "/tags")
    Fabricate(:sidebar_section_link, sidebar_section: sidebar_section, linkable: sidebar_url_1)
    sidebar_url_2 = Fabricate(:sidebar_url, name: "Sidebar Categories", value: "/categories")
    Fabricate(:sidebar_section_link, sidebar_section: sidebar_section, linkable: sidebar_url_2)

    visit("/latest")
    expect(sidebar).to have_no_add_section_button
    expect(sidebar).to have_section("Public section")
    expect(sidebar).to have_section_link("Sidebar Tags")
    expect(sidebar).to have_section_link("Sidebar Categories")
  end
end
