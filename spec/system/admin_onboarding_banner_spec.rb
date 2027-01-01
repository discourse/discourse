# frozen_string_literal: true

describe "Admin Onboarding Banner" do
  fab!(:admin)
  fab!(:general_category) { Fabricate(:category, name: "General") }

  let(:banner) { PageObjects::Components::AdminOnboardingBanner.new }
  let(:design_wizard_panel) { PageObjects::Components::DesignWizardPanel.new }
  let(:create_invite_modal) { PageObjects::Modals::CreateInviteWithRoles.new }
  let(:category_page) { PageObjects::Pages::Category.new }
  let(:category_form) { PageObjects::Components::FormKit.new(".form-kit") }
  let(:category_type_card) { PageObjects::Components::CategoryTypeCard.new }
  let(:cdp) { PageObjects::CDP.new }

  # plugins can register more category types, which adds a type step first
  def open_category_form_from_banner
    banner.click_step_action("create_category")
    expect(page).to have_current_path(%r{\A/new-category/(setup|general)\z})
    if page.current_path == "/new-category/setup"
      category_type_card.find_type_card("discussion").click
    end
    expect(page).to have_current_path("/new-category/general")
  end

  before do
    SiteSetting.enable_site_owner_onboarding = true
    SiteSetting.default_theme_id = Theme.foundation_theme.id

    sign_in(admin)
  end

  describe "banner visibility" do
    fab!(:regular_user, :user)

    # parity: onboarding-banner.show
    # parity: onboarding-banner.checklist-only
    # parity: onboarding-banner.access.admin-only
    # parity: onboarding-banner.setting-disabled
    it "shows only the checklist to admins, hides for non-admins or when disabled, and can be dismissed early" do
      SiteSetting.mcp_server_enabled = true
      McpPrimitive.create!(kind: "tool", identifier: "discourse_get_setup_guide", enabled: true)

      visit("/")
      expect(banner).to be_visible
      expect(banner).to have_no_tabs
      expect(banner.step_names).to eq(%w[select_theme create_category invite_collaborators])

      banner.close

      expect(SiteSetting.enable_site_owner_onboarding).to eq(false)
      try_until_success do
        expect(
          UserHistory.exists?(
            action: UserHistory.actions[:admin_onboarding_dismissed],
            acting_user_id: admin.id,
          ),
        ).to eq(true)
      end

      visit("/")
      expect(banner).to be_not_visible

      SiteSetting.enable_site_owner_onboarding = true
      sign_in(regular_user)
      visit("/")
      expect(banner).to be_not_visible
    end
  end

  describe "create category step" do
    def create_category_step_logged?
      UserHistory.exists?(
        action: UserHistory.actions[:admin_onboarding_step_completed],
        acting_user_id: admin.id,
        subject: "create_category",
      )
    end

    # parity: onboarding-banner.create-category
    it "stays open on category edits and abandoned creations, completing only after saving a new category" do
      category_page.visit_general(general_category)
      category_form.field("name").fill_in("General chat")
      category_page.save_settings
      expect(PageObjects::Components::Toasts.new).to have_success(I18n.t("js.saved"))

      visit("/")
      expect(banner.step_not_completed?("create_category")).to eq(true)
      expect(create_category_step_logged?).to eq(false)

      open_category_form_from_banner

      visit("/")
      expect(banner.step_not_completed?("create_category")).to eq(true)

      open_category_form_from_banner

      category_form.field("name").fill_in("Announcements")
      category_page.save_settings
      expect(page).to have_current_path(%r{\A/c/announcements/\d+\z})

      try_until_success { expect(create_category_step_logged?).to eq(true) }

      visit("/")
      expect(banner.step_completed?("create_category")).to eq(true)
    end
  end

  describe "invite step" do
    # parity: onboarding-banner.invite
    it "completes the invite step for an invite created from the invites page" do
      Fabricate(:invite, invited_by: admin, email: "existing@example.com") # avoid the empty state

      PageObjects::Pages::UserInvitedPending.new.visit(admin)
      cdp.allow_clipboard
      find(".user-invite-buttons .btn", match: :first).click
      create_invite_modal.save_button.click
      expect(create_invite_modal).to have_summary
      create_invite_modal.close

      visit("/")
      expect(banner.step_completed?("invite_collaborators")).to eq(true)
    end
  end

  describe "select theme step" do
    let(:dark_only_palette) do
      ColorScheme.create_from_base(
        name: "Midnight",
        base_scheme_id: ColorScheme::NAMES_TO_ID_MAP["Dark"],
      )
    end

    # parity: onboarding-banner.select-theme
    it "keeps a custom default theme until another is chosen and docks to the bottom on a narrow viewport" do
      admin.update!(uploaded_avatar: Fabricate(:image_upload, width: 100, height: 100))
      custom_theme = Fabricate(:theme)
      custom_theme.set_default!

      visit("/")
      banner.click_step_action("select_theme")

      expect(design_wizard_panel).to be_visible
      expect(page).to have_current_path("/")
      expect(design_wizard_panel).to have_no_selected_theme
      expect(design_wizard_panel).to have_disabled_next

      page.current_window.resize_to(320, 740)

      dimensions = design_wizard_panel.layout_dimensions

      expect(dimensions[:panel_width]).to be <= dimensions[:viewport_width]
      expect(dimensions[:document_scroll_width]).to be <= dimensions[:viewport_width]

      # a full-height rail would hide the page it previews
      expect(dimensions[:panel_bottom]).to be_within(1).of(dimensions[:viewport_height])
      expect(dimensions[:panel_top]).to be > dimensions[:viewport_height] * 0.25

      page.current_window.resize_to(1400, 1400)

      design_wizard_panel.select_theme(Theme.horizon_theme.id)

      expect(page).to have_current_path("/latest?preview_theme_id=#{Theme.horizon_theme.id}")
      expect(design_wizard_panel).to be_visible
      expect(design_wizard_panel).to have_selected_theme(Theme.horizon_theme)
    end

    # parity: onboarding-banner.select-theme
    it "leaves canceled theme and invite steps incomplete and completes the invite step on save" do
      visit("/")
      expect(banner.step_not_completed?("select_theme")).to eq(true)

      banner.click_step_action("select_theme")

      expect(design_wizard_panel).to be_visible
      expect(design_wizard_panel).to have_site_sidebar

      design_wizard_panel.next_step
      design_wizard_panel.select_palette("default")
      expect(design_wizard_panel).to have_palette_preview

      design_wizard_panel.close

      expect(design_wizard_panel).to be_hidden
      expect(design_wizard_panel).to have_no_palette_preview
      expect(banner.step_not_completed?("select_theme")).to eq(true)

      expect(banner.step_not_completed?("invite_collaborators")).to eq(true)

      banner.click_step_action("invite_collaborators")
      expect(create_invite_modal).to be_open
      create_invite_modal.close
      expect(create_invite_modal).to be_closed
      expect(banner.step_not_completed?("invite_collaborators")).to eq(true)

      banner.click_step_action("invite_collaborators")
      expect(create_invite_modal).to be_open
      cdp.allow_clipboard
      create_invite_modal.save_button.click
      expect(create_invite_modal).to have_summary

      create_invite_modal.close

      expect(banner.step_completed?("invite_collaborators")).to eq(true)
    end

    # parity: onboarding-banner.select-theme.palettes
    it "saves light-only, dark-only, custom dark-only, and paired light/dark palettes" do
      dark_only_palette
      visit("/")
      banner.click_step_action("select_theme")
      design_wizard_panel.next_step

      expect(design_wizard_panel).to have_palette_mode("both")
      expect(design_wizard_panel).to have_selected_palette("default")
      expect(design_wizard_panel).to have_palette("dracula")
      expect(design_wizard_panel).to have_no_palette("custom_#{dark_only_palette.id}")

      design_wizard_panel.select_palette_mode("dark")
      expect(design_wizard_panel).to have_palette("custom_#{dark_only_palette.id}")

      design_wizard_panel.select_palette_mode("light")
      expect(design_wizard_panel).to have_no_palette("custom_#{dark_only_palette.id}")

      design_wizard_panel.select_palette("solarized")
      design_wizard_panel.next_step
      design_wizard_panel.save

      expect(design_wizard_panel).to be_hidden
      expect(banner).to be_visible
      theme = Theme.find_default
      expect(theme.color_scheme.base_scheme_id).to eq(
        ColorScheme::NAMES_TO_ID_MAP["Solarized Light"],
      )
      expect(theme.dark_color_scheme_id).to be_nil

      banner.click_step_action("select_theme")
      design_wizard_panel.next_step
      design_wizard_panel.select_palette_mode("dark")
      design_wizard_panel.select_palette("dracula")
      design_wizard_panel.next_step
      design_wizard_panel.save

      expect(design_wizard_panel).to be_hidden
      expect(banner).to be_visible
      theme = Theme.find_default
      dracula_id = ColorScheme::NAMES_TO_ID_MAP["Dracula"]
      expect(theme.color_scheme.base_scheme_id).to eq(dracula_id)
      expect(theme.dark_color_scheme.base_scheme_id).to eq(dracula_id)

      banner.click_step_action("select_theme")
      design_wizard_panel.next_step
      design_wizard_panel.select_palette_mode("both")
      design_wizard_panel.select_palette("solarized")
      design_wizard_panel.next_step
      design_wizard_panel.save

      expect(design_wizard_panel).to be_hidden
      expect(banner).to be_visible
      theme = Theme.find_default
      expect(theme.color_scheme.base_scheme_id).to eq(
        ColorScheme::NAMES_TO_ID_MAP["Solarized Light"],
      )
      expect(theme.dark_color_scheme.base_scheme_id).to eq(
        ColorScheme::NAMES_TO_ID_MAP["Solarized Dark"],
      )

      banner.click_step_action("select_theme")
      design_wizard_panel.next_step
      design_wizard_panel.select_palette_mode("dark")
      design_wizard_panel.select_palette("custom_#{dark_only_palette.id}")
      expect(design_wizard_panel).to have_selected_palette("custom_#{dark_only_palette.id}")
      design_wizard_panel.next_step
      design_wizard_panel.save

      expect(design_wizard_panel).to be_hidden
      expect(banner).to be_visible
      expect(Theme.find_default.dark_color_scheme_id).to eq(dark_only_palette.id)
    end

    # parity: onboarding-banner.select-theme.palettes
    it "keeps palettes members can switch between" do
      horizon = Theme.horizon_theme
      horizon.set_default!
      ColorScheme.where(theme_id: horizon.id).update_all(user_selectable: true)

      visit("/")
      banner.click_step_action("select_theme")
      design_wizard_panel.next_step
      design_wizard_panel.next_step
      design_wizard_panel.save

      expect(banner).to be_visible
      expect(ColorScheme.where(theme_id: horizon.id).pluck(:user_selectable)).to all(eq(true))
    end

    # parity: onboarding-banner.select-theme
    it "previews and applies the design choices and marks step complete" do
      SiteSetting.desktop_category_page_style = "categories_and_latest_topics"
      visit("/")
      banner.click_step_action("select_theme")

      expect(design_wizard_panel).to be_visible

      # picking another theme reloads the page with a theme preview and the
      # wizard resumes in the sheet
      design_wizard_panel.select_theme(Theme.horizon_theme.id)
      expect(page).to have_current_path("/latest?preview_theme_id=#{Theme.horizon_theme.id}")
      expect(design_wizard_panel).to be_visible

      design_wizard_panel.next_step
      design_wizard_panel.select_palette("royal")
      expect(design_wizard_panel).to have_palette_preview

      design_wizard_panel.next_step
      design_wizard_panel.select_body_font("lato")
      design_wizard_panel.select_homepage("categories")
      design_wizard_panel.save

      # Page reloads after saving; wait for it to complete
      expect(banner).to be_visible
      expect(design_wizard_panel).to be_hidden
      expect(banner.step_completed?("select_theme")).to eq(true)

      expect(SiteSetting.default_theme_id).to eq(Theme.horizon_theme.id)
      horizon = Theme.horizon_theme
      expect(horizon.color_scheme.name).to eq("Royal")
      expect(SiteSetting.base_font).to eq("lato")
      expect(SiteSetting.default_homepage).to eq("categories")
      expect(SiteSetting.desktop_category_page_style).to eq("categories_boxes")

      # the reload must not cancel the in-flight audit write
      expect(
        UserHistory.where(
          action: UserHistory.actions[:admin_onboarding_step_completed],
          acting_user_id: admin.id,
        ).pluck(:subject),
      ).to eq(["select_theme"])
    end
  end

  describe "steps completed away from the banner" do
    def log_steps(*steps)
      steps.each { |step| StaffActionLogger.new(admin).log_admin_onboarding_step_completed(step) }
    end

    def onboarding_completed_logged?
      UserHistory.exists?(
        action: UserHistory.actions[:admin_onboarding_completed],
        acting_user_id: admin.id,
      )
    end

    # parity: onboarding-banner.external-completion
    it "ticks a step completed live and finishes onboarding when the last step completes live" do
      log_steps("select_theme")
      visit("/")
      expect(banner).to be_visible
      expect(banner.step_not_completed?("create_category")).to eq(true)

      CategoryCreator.create(admin.guardian, name: "Made by an agent")

      expect(banner.step_completed?("create_category")).to eq(true)
      expect(banner.step_not_completed?("invite_collaborators")).to eq(true)

      Invite.generate(admin, email: "agent@example.com")

      expect(banner).to be_not_visible
      expect(PageObjects::Components::Toasts.new).to have_success(
        I18n.t("js.admin_onboarding_banner.congrats_onboarding_complete"),
      )
      try_until_success do
        expect(SiteSetting.enable_site_owner_onboarding).to eq(false)
        expect(onboarding_completed_logged?).to eq(true)
      end
    end

    # parity: onboarding-banner.external-completion
    it "finishes onboarding on the next visit when every step was done elsewhere" do
      log_steps("select_theme", "create_category", "invite_collaborators")

      visit("/")

      expect(banner).to be_not_visible
      try_until_success { expect(onboarding_completed_logged?).to eq(true) }
    end
  end

  describe "completing all steps" do
    # parity: onboarding-banner.complete
    it "disables onboarding when select theme is completed last" do
      visit("/")

      open_category_form_from_banner
      category_form.field("name").fill_in("Announcements")
      category_page.save_settings
      expect(page).to have_current_path(%r{\A/c/announcements/\d+\z})
      visit("/")

      expect(banner.step_completed?("create_category")).to eq(true)

      banner.click_step_action("invite_collaborators")
      cdp.allow_clipboard
      create_invite_modal.save_button.click
      expect(create_invite_modal).to have_summary
      create_invite_modal.close

      expect(banner.step_completed?("invite_collaborators")).to eq(true)

      banner.click_step_action("select_theme")
      expect(design_wizard_panel).to be_visible
      design_wizard_panel.next_step
      design_wizard_panel.next_step
      design_wizard_panel.save

      # Page reloads after saving; banner disappears when all steps complete
      expect(banner).to be_not_visible
      expect(SiteSetting.enable_site_owner_onboarding).to eq(false)

      try_until_success do
        expect(
          UserHistory.where(
            action: UserHistory.actions[:admin_onboarding_step_completed],
            acting_user_id: admin.id,
          ).pluck(:subject),
        ).to contain_exactly("create_category", "invite_collaborators", "select_theme")

        expect(
          UserHistory.exists?(
            action: UserHistory.actions[:admin_onboarding_completed],
            acting_user_id: admin.id,
          ),
        ).to eq(true)
      end
    end
  end
end
