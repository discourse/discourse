# frozen_string_literal: true

describe "UiKit | DSelect page object by value" do
  fab!(:admin)

  def select_at(identifier)
    PageObjects::Components::UiKit::DSelect.at("[data-identifier='#{identifier}'][data-trigger]")
  end

  before do
    SiteSetting.styleguide_enabled = true
    sign_in(admin)
  end

  it "drives selects by value and by name, scoped to each select, across the examples" do
    expect {
      PageObjects::Components::UiKit::DSelect.by_identifier("sg-x'] , [data-content")
    }.to raise_error(ArgumentError, /unsafe DSelect identifier/)

    # Built before the page renders, on the root and on an inner input.
    default_select = select_at("sg-default")
    inner =
      PageObjects::Components::UiKit::DSelect.at(
        "[data-identifier='sg-default'][data-trigger] .d-select__input",
      )
    multi = select_at("sg-multi")

    visit "/styleguide/molecules/select?group=start"

    expect(default_select).to have_placeholder("Choose a status")
    screenshot_marker(label: "styleguide-select")
    expect(default_select).to have_no_placeholder("Choose a mountain")
    expect(default_select.placeholder).to eq("Choose a status")
    expect(default_select).to have_accessible_name("Options")
    expect(default_select).to have_no_accessible_name("Status")
    expect(default_select.accessible_name).to eq("Options")
    expect(default_select).to be_enabled
    expect(default_select).to have_no_clear
    expect { multi.has_label?("Voyager 1") }.to raise_error(ArgumentError, /have_chips/)
    expect(default_select).to be_single
    expect(multi).to be_multiple
    # Each check also says no when it should, read once without the wait.
    using_wait_time(0) do
      expect(default_select.has_placeholder?("Choose a mountain")).to eq(false)
      expect(default_select.has_no_placeholder?("Choose a status")).to eq(false)
      expect(default_select.has_accessible_name?("Status")).to eq(false)
      expect(default_select.has_no_accessible_name?("Options")).to eq(false)
      expect(default_select.disabled?).to eq(false)
      expect(default_select.has_clear?).to eq(false)
      expect(default_select.multiple?).to eq(false)
      expect(multi.single?).to eq(false)
    end

    opened = PageObjects::Components::UiKit::DSelect.by_identifier("sg-multi")
    other = PageObjects::Components::UiKit::DSelect.by_identifier("sg-default")
    other.focus
    expect(other.input_focused?).to eq(true)
    opened.open
    expect(opened.options.size).to be > 0
    # Reads and checks of rows need an open select, like the QUnit ones; none opens it.
    using_wait_time(0) do
      [
        [:options],
        [:option_values],
        [:option_element, "draft"],
        [:option_elements],
        [:create_option_element],
        [:has_option?, "draft"],
        [:has_no_option?, "draft"],
        [:has_options?, "draft"],
        [:has_no_options?, "draft"],
        [:has_option_labels?, "Draft"],
        [:has_no_option_labels?, "Draft"],
        [:has_no_create_option?],
        [:has_no_selected_option?],
        %i[message empty],
        %i[has_message? empty],
        %i[has_no_message? empty],
        %i[has_option_icon? draft globe],
        %i[has_no_option_icon? draft],
        [:group_headers],
        %i[has_group_headers? Fruit],
        [:has_no_group_headers?],
        %i[has_divider_before? draft],
        [:has_no_dividers?],
        [:has_no_footer?],
        [:has_no_list_header?],
        [:has_no_loading_list?],
        [:footer_element],
        [:panel_element],
      ].each do |name, *args|
        expect { other.public_send(name, *args) }.to raise_error(
          Capybara::ExpectationNotMet,
          /closed/,
        ),
        name.to_s
      end
    end
    expect(opened.input_focused?).to eq(true)
    expect(other.input_blurred?).to eq(true)
    opened.close

    default_select.open
    expect(default_select).to have_active_option("draft")
    screenshot_marker(label: "styleguide-select-open", only: :desktop)
    expect(default_select).to have_no_active_option("published")
    expect(default_select).to have_options("draft", "published", "archived", "scheduled")
    expect(default_select).to have_no_options("draft", "published")
    expect(default_select).to have_option_labels("Draft", "Published", "Archived", "Scheduled")
    expect(default_select).to have_no_option_labels("Draft")
    expect(default_select).to have_no_none_option
    expect(default_select).to have_no_create_option
    using_wait_time(0) do
      expect(default_select.has_active_option?("published")).to eq(false)
      expect(default_select.has_no_active_option?("draft")).to eq(false)
      expect(default_select.has_options?("draft")).to eq(false)
      expect(default_select.has_no_options?(%w[draft published archived scheduled])).to eq(false)
      expect(default_select.has_option_labels?("Draft")).to eq(false)
      expect(default_select.has_no_option_labels?(%w[Draft Published Archived Scheduled])).to eq(
        false,
      )
      expect(default_select.has_none_option?).to eq(false)
      expect(default_select.has_create_option?).to eq(false)
    end
    default_select.select_by_index(1)
    expect(default_select).to have_value("published")
    expect(default_select).to have_label("Published")
    expect(default_select).to have_no_label("Draft")
    using_wait_time(0) do
      expect(default_select.has_label?("Draft")).to eq(false)
      expect(default_select.has_no_label?("Published")).to eq(false)
    end
    expect(default_select).to have_name("Published")
    expect(default_select.label_element.value).to eq("Published")
    expect(default_select.value).to eq("published")
    expect(default_select.name).to eq("Published")
    inner.select_by_name("Archived")
    expect(default_select).to have_value("archived")
    expect(default_select).to have_no_name("Published")
    default_select.open
    expect(default_select).to have_option("draft")
    expect(default_select).to have_no_option("missing")
    expect(default_select).to have_option_name("Scheduled")
    expect(default_select).to have_no_option_name("Missing")
    expect(default_select.option_values).to eq(%w[draft published archived scheduled])
    expect(default_select.option_elements.map { |row| row["data-value"] }).to eq(
      %w[draft published archived scheduled],
    )
    expect(default_select).to have_no_option_icon("draft")
    expect(default_select.option("draft").icon).to be_nil
    expect(default_select.option("draft").selected_icon).to eq("check")
    using_wait_time(0) do
      expect(default_select.has_option_icon?("draft", "globe")).to eq(false)
      expect(default_select.has_no_option_icon?("missing")).to eq(false)
    end
    default_select.close
    # A typeahead opens from typing, like the QUnit `search`, without a click first.
    page.execute_script(
      "window.dSelectClicks = 0; arguments[0].addEventListener('click', () => window.dSelectClicks++)",
      default_select.root,
    )
    default_select.search("pub")
    expect(default_select.query).to eq("pub")
    expect(default_select).to be_open
    expect(page.evaluate_script("window.dSelectClicks")).to eq(0)
    expect(default_select).to have_no_message(:empty)
    expect(default_select.message(:empty)).to be_nil
    expect(default_select).to have_search_field
    default_select.search("zzz")
    no_results = I18n.t("js.d_select.no_results_for", query: "zzz")
    expect(default_select).to have_message(:empty)
    expect(default_select).to have_message(:empty, no_results)
    expect(default_select.message(:empty)).to eq(no_results)
    using_wait_time(0) do
      expect(default_select.has_message?(:empty, "No results")).to eq(false)
      expect(default_select.has_no_message?(:empty)).to eq(false)
    end
    expect { default_select.message(:nope) }.to raise_error(/unknown message kind nope/)
    default_select.close
    expect(page).to have_css("[data-identifier='sg-default'][data-trigger][aria-expanded='false']")

    multi.select("301")
    multi.select("305")
    expect(multi).to have_value("301,305")
    expect(multi).to have_name("Hubble Space Telescope,Voyager 1")
    multi.remove("301")
    expect(multi).to have_value("305")
    multi.close
    # A paste goes through the select's parser, as a user's paste does.
    multi.paste("Hubble Space Telescope|James Webb Space Telescope")
    expect(multi).to have_value("305,301,302")
    names = ["Voyager 1", "Hubble Space Telescope", "James Webb Space Telescope"]
    expect(multi).to have_chip_names(*names)
    expect(multi).to have_no_chip_names(*names.reverse)
    using_wait_time(0) { expect(multi.has_chip_names?(*names.reverse)).to eq(false) }
    expect(multi).to have_chip("301")
    expect(multi).to have_chip_name("James Webb Space Telescope")
    expect(multi.chip_element("301")).to have_text("Hubble Space Telescope")
    multi.remove("301")
    multi.remove("302")
    expect(multi).to have_no_chip("301")
    expect(multi).to have_no_chip_name("James Webb Space Telescope")
    using_wait_time(0) do
      expect(multi.has_chip?("301")).to eq(false)
      expect(multi.has_no_chip?("305")).to eq(false)
      expect(multi.has_chip_name?("Voyager")).to eq(false)
      expect(multi.has_no_chip_name?("Voyager 1")).to eq(false)
      expect(multi.has_chip_names?("Voyager 1", "Hubble Space Telescope")).to eq(false)
      expect(multi.has_no_chip_names?("Voyager 1")).to eq(false)
      expect { multi.chip_element("301") }.to raise_error(Capybara::ElementNotFound)
    end
    multi.close
    default_select.select("scheduled")
    expect(multi).to have_value("305")

    static = select_at("sg-static")
    static.close
    expect(static).to have_no_search_field
    using_wait_time(0) do
      expect(static.has_search_field?).to eq(false)
      expect(default_select.has_no_search_field?).to eq(false)
    end
    expect(static.query).to eq("")
    expect(static.root).to match_css("[aria-expanded='false']")
    static.select("mentions")
    expect(static).to have_value("mentions")

    # Hooks with punctuation compare literally rather than as selector syntax.
    literal = "both'\"quotes\\and[brackets],"
    multi.remove("305")
    multi.open
    expect(multi).to have_option("302")
    page.execute_script(
      "arguments[0].setAttribute('data-value', arguments[1]); arguments[0].setAttribute('data-name', arguments[1]);",
      multi.option_element("302"),
      literal,
    )
    expect(multi).to have_option_name(literal)
    multi.select_by_name(literal)
    expect(multi).to have_value("302")

    # Negative matchers wait for a value that is still going away.
    page.execute_script(
      "setTimeout(() => arguments[0].setAttribute('data-value', ''), 200);",
      static.root,
    )
    expect(static).to have_no_value("mentions")

    visit "/styleguide/molecules/select?group=selection"
    clearable = select_at("sg-clearable")
    expect(clearable).to have_value("303")
    expect(clearable).to have_clear
    using_wait_time(0) { expect(clearable.has_no_clear?).to eq(false) }
    clearable.clear
    expect(clearable).to have_value("")
    expect(clearable).to have_no_clear
    expect(select_at("sg-disabled")).to be_disabled
    using_wait_time(0) { expect(select_at("sg-disabled").enabled?).to eq(false) }
    none = select_at("sg-none")
    none.open
    expect(none).to have_none_option
    expect(none).to have_none_option("None")
    using_wait_time(0) do
      expect(none.has_no_none_option?).to eq(false)
      expect(none.has_none_option?("Nothing")).to eq(false)
    end
    none.close
    locked = select_at("sg-locked-values")
    expect(locked).to have_locked_value(1)
    expect(locked).to have_no_locked_value(11)
    expect { locked.remove(1) }.to raise_error(/1 is locked/)
    expect { locked.remove_by_name("Astronomy") }.to raise_error(/Astronomy is locked/)
    locked.remove(11)
    expect(locked).to have_chips(1, 2)
    page.execute_script(<<~JS)
      document.querySelector("[data-identifier='sg-locked-values'] [data-value='1'] button").removeAttribute("aria-disabled")
    JS
    using_wait_time(0) { expect(locked.has_locked_value?(1)).to eq(false) }
    toggle_list = select_at("sg-static-toggle")
    expect(toggle_list).to have_caption(I18n.t("js.styleguide.sections.select.static_toggle_label"))
    expect(toggle_list).to have_no_more_chips
    strip = select_at("sg-locked-strip")
    expect(strip).to have_more_chips("+2")
    expect(strip).to have_no_caption
    using_wait_time(0) do
      expect(toggle_list.has_caption?("Other")).to eq(false)
      expect(toggle_list.has_no_caption?).to eq(false)
      expect(strip.has_more_chips?("2")).to eq(false)
      expect(strip.has_no_more_chips?).to eq(false)
    end
    toggle = select_at("sg-toggle")
    toggle.search("Matter")
    expect(toggle).to have_option("matterhorn")
    expect(toggle).to have_no_option("zugspitze")
    toggle.close
    maximum = select_at("sg-maximum")
    maximum.open
    expect(maximum).to have_disabled_option("12")
    screenshot_marker(label: "styleguide-select-maximum", only: :desktop)
    expect(maximum).to have_message(:limit, I18n.t("js.d_select.maximum", count: 3))
    maximum.close

    visit "/styleguide/molecules/select?group=showcases"
    screenshot_marker(label: "styleguide-select-pickers", only: :desktop)
    colors = select_at("sg-frame-colors")
    colors.open_trigger
    expect(colors).to have_listbox
    screenshot_marker(label: "styleguide-select-colors", only: :desktop)
    colors.close
    bag = select_at("sg-ride-bag")
    bag.open
    expect(bag).to have_no_option_description("tyre-levers")
    bag.search("bell")
    expect(bag).to have_create_option("bell")
    expect(bag.create_option_element["data-value"]).to eq("bell")
    expect(bag).to have_no_create_option("horn")
    using_wait_time(0) do
      expect(bag.has_create_option?("horn")).to eq(false)
      expect(bag.has_no_create_option?("bell")).to eq(false)
    end
    bag.close
    pace = select_at("sg-ride-pace")
    pace.open
    recovery = "Easy spinning to loosen the legs after a hard day."
    expect(pace).to have_option_description("recovery", recovery)
    expect(pace).to have_no_option_description("recovery", "Easy spinning")
    using_wait_time(0) do
      expect(pace.has_option_description?("recovery", "Easy spinning")).to eq(false)
      expect(pace.has_option_description?("missing", recovery)).to eq(false)
      expect(pace.has_no_option_description?("recovery")).to eq(false)
      expect(pace.has_no_option_description?("missing")).to eq(false)
      expect(pace.has_no_option_description?("recovery", recovery)).to eq(false)
    end
    pace.close
    # Each trail row also shows its ride count, so its label is longer than its name.
    trails = select_at("sg-trails")
    trails.open
    names = [
      "Riverside loop",
      "Quarry climb",
      "Ridge traverse",
      "Night owl descent",
      "Harbour sprint",
      "Forest switchbacks",
    ]
    expect(trails).to have_option_names(*names)
    expect(trails).to have_no_option_names(*names.reverse)
    using_wait_time(0) do
      expect(trails.has_option_names?(*names.reverse)).to eq(false)
      expect(trails.has_no_option_names?(*names)).to eq(false)
      expect(trails.has_option_labels?(*names)).to eq(false)
    end
    trails.close
    # 118 elements under family headings, 11 mounted at a time: the walk reads them all, and
    # an index counts options only, not headings.
    elements = select_at("sg-elements")
    elements.open
    expect(elements.option_values.size).to eq(118)
    elements.select_by_index(2)
    expect(elements).to have_value("N")

    visit "/styleguide/molecules/select?group=data"
    later = select_at("sg-async-update")
    expect(later).to have_no_pending_update
    later.select("suggest")
    expect(later).to have_pending_update
    using_wait_time(0) { expect(later.has_no_pending_update?).to eq(false) }
    expect(later).to have_no_pending_update
    using_wait_time(0) { expect(later.has_pending_update?).to eq(false) }
    expect(later).to have_value("matterhorn")
    paged = select_at("sg-paged")
    paged.open
    expect(paged).to have_loading_list
    expect(paged).to have_no_loading_list
    paged.scroll_listbox_to_bottom
    # Rows paging in below the loaded ones are placeholders too, but not the loading list.
    expect(page).to have_css(
      ".d-select__panel[data-select-id='#{paged.root["data-select-id"]}'] " \
        "[role='listbox']:not(.--loading) .d-select__skeleton",
    )
    using_wait_time(0) { expect(paged.has_loading_list?).to eq(false) }
    paged.close
    min_chars = select_at("sg-min-chars")
    min_chars.open
    expect(min_chars).to have_message(:min_chars, I18n.t("js.d_select.min_chars", count: 3))
    min_chars.close
    # Row 60 of 5,000 is not mounted when the list opens.
    large = select_at("sg-large-list")
    large.open
    expect(large).to have_option("1")
    screenshot_marker(label: "styleguide-select-large-window", only: :desktop)
    large.close
    large.select(60)
    expect(large).to have_value("60")
    error = select_at("sg-error")
    error.open_trigger
    using_wait_time(5) { expect(error).to have_message(:error) }
    screenshot_marker(label: "styleguide-select-error", only: :desktop)
    error.close

    visit "/styleguide/molecules/select?group=content"
    screenshot_marker(label: "styleguide-select-selection-resting", only: :desktop)
    divided = select_at("sg-dividers-on")
    divided.open
    expect(divided).to have_dividers_before("elbrus", "fuji", "hermon")
    expect(divided).to have_no_dividers_before("elbrus")
    expect(divided).to have_divider_before("fuji")
    expect(divided).to have_divider_after("kazbek")
    expect(divided).to have_no_divider_before("mont-blanc")
    expect(divided).to have_no_divider_after("mont-blanc")
    expect(divided).to have_no_group_headers
    expect(divided.group_headers).to eq([])
    using_wait_time(0) do
      expect(divided.has_divider_before?("matterhorn")).to eq(false)
      expect(divided.has_no_divider_after?("etna")).to eq(false)
      expect(divided.has_divider_before?("no-such-row")).to eq(false)
      expect(divided.has_no_divider_before?("no-such-row")).to eq(false)
      expect(divided.has_no_dividers?).to eq(false)
      expect(divided.has_dividers_before?("fuji", "elbrus", "hermon")).to eq(false)
    end
    divided.close
    flat = select_at("sg-dividers-off")
    flat.open
    expect(flat).to have_no_dividers
    flat.close
    grouped = select_at("sg-grouped")
    grouped.open
    headers = ["Aa Latin", "Жж Cyrillic", "山 Chinese, Japanese and Korean", "ع א Right-to-left"]
    expect(grouped).to have_group_headers(*headers)
    screenshot_marker(label: "styleguide-select-grouped", only: :desktop)
    expect(grouped.group_headers.first).to eq(headers.first)
    using_wait_time(0) do
      expect(grouped.has_group_headers?(*headers.reverse)).to eq(false)
      expect(grouped.has_no_group_headers?).to eq(false)
    end
    grouped.close

    icons = select_at("sg-row-icons")
    expect(icons).to have_icon("eye-slash")
    icons.open
    expect(icons).to have_option_icon("public", "globe")
    expect(icons.option("public").icon).to eq("globe")
    expect(icons.option_icon_element("public")[:class]).to include("d-icon-globe")
    expect(icons.option_description_element("public")).to have_text(
      I18n.t("js.styleguide.sections.select.topic_visibility.public_description"),
    )
    expect(icons.panel_element).to have_text(
      I18n.t("js.styleguide.sections.select.topic_visibility.private"),
    )
    using_wait_time(0) do
      expect(icons.has_option_icon?("public", "lock")).to eq(false)
      expect(icons.has_no_option_icon?("public")).to eq(false)
      expect(icons.has_no_icon?).to eq(false)
    end
    icons.close
    expect(select_at("sg-chip-icons")).to have_no_icon
    expect { select_at("sg-chip-icons").label_element }.to raise_error(ArgumentError, /chips/)

    visit "/styleguide/molecules/select?group=appearance"
    icon_only = select_at("sg-icon-only")
    icon_only.open_trigger
    screenshot_marker(label: "styleguide-select-icon-only", only: :desktop)
    icon_only.close
    caret = select_at("sg-caret")
    expect(caret).to have_caret
    expect(caret).to have_caret("caret-down")
    expect(caret.caret_element[:class]).to include("d-icon-caret-down")
    expect(caret).to have_no_icon
    expect(caret.label_element.text).to eq(caret.placeholder)
    fixed = select_at("sg-icon")
    expect(fixed).to have_icon("globe")
    expect(fixed.icon_element[:class]).to include("d-icon-globe")
    using_wait_time(0) do
      expect(caret.has_caret?("caret-up")).to eq(false)
      expect(caret.has_no_caret?).to eq(false)
      expect(fixed.has_icon?("star")).to eq(false)
      expect(fixed.has_no_icon?).to eq(false)
    end

    visit "/styleguide/molecules/select?group=list"
    loading = PageObjects::Components::UiKit::DSelect.at("[data-identifier='sg-list-loading']")
    expect(loading).to have_loading_list
    using_wait_time(0) { expect(loading.has_no_loading_list?).to eq(false) }
    expect(loading).to have_no_loading_list
    using_wait_time(0) { expect(loading.has_loading_list?).to eq(false) }
    framed = PageObjects::Components::UiKit::DSelect.at("[data-identifier='sg-list-header-footer']")
    expect(framed).to have_list_header
    expect(framed).to have_footer
    expect(framed.list_header_element).to have_text(
      I18n.t("js.styleguide.sections.select.list_suggested"),
    )
    expect(framed.footer_element).to have_text(
      I18n.t("js.styleguide.sections.select.list_remaining", count: 3),
    )
    single_list = PageObjects::Components::UiKit::DSelect.at("[data-identifier='sg-list-single']")
    many_list =
      PageObjects::Components::UiKit::DSelect.at("[data-identifier='sg-list-hide-selected']")
    expect(single_list).to be_single
    expect(many_list).to be_multiple
    expect(single_list).to have_no_caret
    expect(single_list).to have_no_footer
    expect(single_list).to have_no_list_header
    expect(single_list.panel_element).to eq(single_list.root)
    expect { single_list.has_pending_update? }.to raise_error(ArgumentError, /list/)
    using_wait_time(0) do
      expect(framed.has_no_footer?).to eq(false)
      expect(framed.has_no_list_header?).to eq(false)
      expect(single_list.has_footer?).to eq(false)
      expect(single_list.has_list_header?).to eq(false)
      expect(single_list.multiple?).to eq(false)
      expect(many_list.single?).to eq(false)
      expect(single_list.has_caret?).to eq(false)
    end
  end

  it "works on mobile", mobile: true do
    visit "/styleguide/molecules/select?group=start"
    default_select = select_at("sg-default")
    default_select.search("arch")
    default_select.select("archived")
    expect(default_select).to have_value("archived")
  end
end
