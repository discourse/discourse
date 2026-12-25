# frozen_string_literal: true

describe "Discourse dev tools" do
  let(:toolbar) { PageObjects::Components::DevTools::Toolbar.new }
  let(:plugin_outlet_debug) { PageObjects::Components::DevTools::PluginOutletDebug.new }
  let(:block_debug) { PageObjects::Components::DevTools::BlockDebug.new }

  it "enables and disables the toolbar and debugs upcoming changes, plugin outlets, and block outlet boundaries" do
    mock_upcoming_change_metadata(
      {
        enable_upload_debug_mode: {
          impact: "other,developers",
          status: :experimental,
          impact_type: "other",
          impact_role: "developers",
        },
      },
    )

    visit("/latest")
    expect(toolbar).to have_no_toolbar

    toolbar.enable
    expect(toolbar).to have_toolbar

    toolbar.open_upcoming_changes_menu
    expect(toolbar).to have_upcoming_changes_menu
    expect(toolbar.upcoming_change_site_setting_value("enable_upload_debug_mode")).to eq(false)
    toolbar.toggle_upcoming_changes_menu_item("enable_upload_debug_mode")
    expect(toolbar.upcoming_change_site_setting_value("enable_upload_debug_mode")).to eq(true)
    toolbar.toggle_upcoming_changes_menu_item("enable_upload_debug_mode")
    expect(toolbar.upcoming_change_site_setting_value("enable_upload_debug_mode")).to eq(false)
    toolbar.close_upcoming_changes_menu
    expect(toolbar).to have_no_upcoming_changes_menu

    toolbar.toggle_plugin_outlets
    expect(plugin_outlet_debug).to have_outlets(minimum: 10)
    expect(plugin_outlet_debug).to have_wrapper_outlet

    plugin_outlet_debug.hover_outlet("home-logo-contents__before")
    expect(plugin_outlet_debug).to have_tooltip
    expect(plugin_outlet_debug).to have_arg(key: "@title")
    expect(plugin_outlet_debug).to have_arg_value(value: "\"#{SiteSetting.title}\"")
    expect(plugin_outlet_debug).to have_github_link

    toolbar.toggle_plugin_outlets
    expect(plugin_outlet_debug).to have_no_outlets

    toolbar.toggle_block_outlet_boundaries
    expect(block_debug).to have_outlet_boundary
    block_debug.hover_outlet_badge
    expect(block_debug).to have_outlet_tooltip
    expect(block_debug).to have_outlet_github_link

    toolbar.disable
    expect(toolbar).to have_no_toolbar
  end

  describe "block debugging" do
    context "with test theme blocks" do
      fab!(:theme) do
        theme_dir = "#{Rails.root.join("spec/fixtures/themes/dev-tools-test-theme")}"
        theme = RemoteTheme.import_theme_from_directory(theme_dir)
        Theme.find(SiteSetting.default_theme_id).child_themes << theme
        theme
      end

      it "debugs block overlays, outlet counts, ghost conditions, args, and reactive toggling" do
        visit("/latest") # Anonymous user, admin condition fails
        toolbar.enable

        # Initially no overlays
        expect(block_debug).to have_no_block_info
        expect(block_debug).to have_no_ghost_block

        toolbar.toggle_block_outlet_boundaries
        block_debug.hover_outlet_badge("hero-blocks")
        expect(block_debug).to have_outlet_tooltip
        expect(block_debug).to have_outlet_block_count(23)
        toolbar.toggle_block_outlet_boundaries

        # Enable visual overlay and ghost blocks - should appear without page refresh
        toolbar.toggle_block_visual_overlay

        expect(block_debug).to have_no_ghost_block
        expect(block_debug).to have_block_info("theme:dev-tools-test:dev-tools-test-block")
        block_debug.hover_block_badge("theme:dev-tools-test:dev-tools-test-block")
        expect(block_debug).to have_block_tooltip
        expect(block_debug).to have_block_title("dev-tools-test-block")
        expect(block_debug).to have_block_location("hero-blocks")
        expect(block_debug).to have_block_arg(key: "title")

        expect(block_debug).to have_block_info("theme:dev-tools-test:debug-args-block")
        block_debug.hover_block_badge("theme:dev-tools-test:debug-args-block")
        expect(block_debug).to have_block_tooltip
        expect(block_debug).to have_block_title("debug-args-block")
        expect(block_debug).to have_block_arg(key: "title")
        expect(block_debug).to have_block_arg(key: "count")
        expect(block_debug).to have_block_arg(key: "enabled")

        toolbar.toggle_ghost_blocks
        expect(block_debug).to have_block_info("theme:dev-tools-test:dev-tools-test-block")
        expect(block_debug).to have_ghost_block("theme:dev-tools-test:dev-tools-conditional-block")

        toolbar.toggle_block_visual_overlay
        expect(block_debug).to have_no_block_info

        expect(block_debug).to have_ghost_block("theme:dev-tools-test:dev-tools-conditional-block")
        block_debug.hover_ghost_badge("theme:dev-tools-test:dev-tools-conditional-block")
        expect(block_debug).to have_ghost_tooltip
        expect(block_debug).to have_conditions
        expect(block_debug).to have_failed_conditions
        expect(block_debug).to have_condition_type("user")

        expect(block_debug).to have_ghost_block("theme:dev-tools-test:debug-conditions-block")
        block_debug.hover_ghost_badge("theme:dev-tools-test:debug-conditions-block")
        expect(block_debug).to have_ghost_tooltip
        expect(block_debug).to have_conditions
        expect(block_debug).to have_failed_conditions
        expect(block_debug).to have_condition_type("AND")
        expect(block_debug).to have_condition_type("user")

        # The outermost group should appear as a ghost since all its children are hidden
        expect(block_debug).to have_ghost_block("group")

        # Verify all 4 levels of nested groups appear as ghosts
        expect(page).to have_css(".block-debug-ghost[data-block-name='group']", minimum: 4)

        # The leaf block should also appear as a ghost
        expect(block_debug).to have_ghost_block("theme:dev-tools-test:nested-ghost-leaf-block")

        # Disable both - should disappear without page refresh
        toolbar.toggle_ghost_blocks
        expect(block_debug).to have_no_block_info
        expect(block_debug).to have_no_ghost_block

        # Re-enable to confirm reactivity works both ways
        toolbar.toggle_block_visual_overlay
        toolbar.toggle_ghost_blocks
        expect(block_debug).to have_block_info("theme:dev-tools-test:dev-tools-test-block")
        expect(block_debug).to have_ghost_block("theme:dev-tools-test:dev-tools-conditional-block")
      end
    end
  end
end
