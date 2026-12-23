# frozen_string_literal: true

describe "Admin About Config Area Page" do
  with_select_controls(false)

  fab!(:admin)
  fab!(:image_upload)

  let(:config_area) { PageObjects::Pages::AdminAboutConfigArea.new }
  let(:about_page) { PageObjects::Pages::About.new }

  fab!(:extra_group_1) { Fabricate(:group, name: "extra1") }
  fab!(:extra_group_2) { Fabricate(:group, name: "extra2") }
  fab!(:extra_group_3) { Fabricate(:group, name: "extra3") }

  before { sign_in(admin) }

  context "when all fields have existing values" do
    before do
      SiteSetting.title = "my forums title"
      SiteSetting.site_description = "this is a description for my forums"
      SiteSetting.about_banner_image = image_upload
      SiteSetting.extended_site_description = "this is an extended description for my forums"
      SiteSetting.short_site_description = "short description for browser tab"

      SiteSetting.community_owner = "kitty"
      SiteSetting.contact_email = "kitty@litterbox.com"
      SiteSetting.contact_url = "https://hello.com"
      SiteSetting.site_contact_username = admin.username
      SiteSetting.site_contact_group_name = admin.groups.first.id.to_s

      SiteSetting.company_name = "kitty company inc."
      SiteSetting.company_url = "https://kitty.company"

      SiteSetting.about_page_extra_groups = "#{extra_group_1.id}|#{extra_group_2.id}"
      SiteSetting.about_page_extra_groups_initial_members = 5
      SiteSetting.about_page_extra_groups_order = "order of creation"
      SiteSetting.about_page_extra_groups_show_description = true
    end

    # parity: about.populates-all-input-fields-correctly
    it "populates all input fields correctly" do
      config_area.visit

      expect(config_area.general_settings_section.community_name_input.value).to eq(
        "my forums title",
      )
      expect(config_area.general_settings_section.community_summary_input.value).to eq(
        "this is a description for my forums",
      )
      expect(config_area.general_settings_section.community_description_editor.value).to eq(
        "this is an extended description for my forums",
      )
      expect(config_area.general_settings_section.community_title_input.value).to eq(
        "short description for browser tab",
      )
      expect(config_area.general_settings_section.banner_image_uploader).to have_uploaded_image

      expect(config_area.contact_information_section.community_owner_input.value).to eq("kitty")
      expect(config_area.contact_information_section.contact_email_input.value).to eq(
        "kitty@litterbox.com",
      )
      expect(config_area.contact_information_section.contact_url_input.value).to eq(
        "https://hello.com",
      )
      expect(
        config_area.contact_information_section.site_contact_user_selector,
      ).to have_selected_value(admin.username)
      expect(
        config_area.contact_information_section.site_contact_group_selector,
      ).to have_selected_value(admin.groups.first.id)

      expect(config_area.your_organization_section.company_name_input.value).to eq(
        "kitty company inc.",
      )
      expect(config_area.your_organization_section.company_url_input.value).to eq(
        "https://kitty.company",
      )

      expect(config_area.group_listing_section.groups_input.value).to eq(
        "#{extra_group_1.id},#{extra_group_2.id}",
      )
      expect(config_area.group_listing_section.initial_members_input.value).to eq("5")
      expect(config_area.group_listing_section.order_input.value).to eq("order of creation")
      expect(config_area.group_listing_section.show_description_input.value).to eq(true)
    end
  end

  describe "the general settings card" do
    # parity: about.saves-fields-corresponding-site-settings
    it "can saves its fields to their corresponding site settings" do
      config_area.visit

      image_file = file_from_fixtures("logo.png", "images")
      config_area.general_settings_section.community_name_input.fill_in("my community name")
      config_area.general_settings_section.community_summary_input.fill_in(
        "here's a bit of a summary",
      )
      config_area.general_settings_section.community_description_editor.fill_in(
        "here's an extended description for the **community**",
      )
      config_area.general_settings_section.community_title_input.fill_in(
        "here's a title for my site",
      )
      config_area.general_settings_section.banner_image_uploader.select_image(image_file.path)
      expect(config_area.general_settings_section.banner_image_uploader).to have_uploaded_image

      config_area.general_settings_section.banner_image_uploader.toggle_lightbox_preview
      expect(config_area.general_settings_section.banner_image_uploader).to have_lightbox_preview
      config_area.general_settings_section.banner_image_uploader.close_lightbox_preview

      config_area.general_settings_section.submit

      expect(config_area.general_settings_section).to have_saved_successfully

      expect(SiteSetting.title).to eq("my community name")
      expect(SiteSetting.site_description).to eq("here's a bit of a summary")
      expect(SiteSetting.extended_site_description).to eq(
        "here's an extended description for the **community**",
      )
      expect(SiteSetting.extended_site_description_cooked).to eq(
        "<p>here’s an extended description for the <strong>community</strong></p>",
      )
      expect(SiteSetting.short_site_description).to eq("here's a title for my site")
      expect(SiteSetting.about_banner_image.sha1).to eq(Upload.generate_digest(image_file))
    end

    describe "the banner image field" do
      # parity: about.remove-uploaded-image
      it "can remove the uploaded image" do
        SiteSetting.about_banner_image = image_upload

        config_area.visit

        config_area.general_settings_section.banner_image_uploader.remove_image

        config_area.general_settings_section.submit
        expect(config_area.general_settings_section).to have_saved_successfully

        expect(SiteSetting.about_banner_image).to eq(nil)
      end

      # parity: about.upload-image-using-keyboard-nav
      it "can upload an image using keyboard nav" do
        config_area.visit

        image_file = file_from_fixtures("logo.png", "images")
        config_area.general_settings_section.banner_image_uploader.select_image_with_keyboard(
          image_file.path,
        )

        expect(config_area.general_settings_section.banner_image_uploader).to have_uploaded_image
      end

      # parity: about.remove-uploaded-image-using-keyboard
      it "can remove the uploaded image using keyboard nav" do
        SiteSetting.about_banner_image = image_upload

        config_area.visit

        config_area.general_settings_section.banner_image_uploader.remove_image_with_keyboard

        config_area.general_settings_section.submit
        expect(config_area.general_settings_section).to have_saved_successfully

        expect(SiteSetting.about_banner_image).to eq(nil)
      end

      context "when login_required is true" do
        before { SiteSetting.login_required = true }

        # parity: about.doesn-t-mark-banner-image
        it "doesn't mark the banner image upload as secure" do
          setup_or_skip_s3_system_test(enable_secure_uploads: true)

          config_area.visit

          image_file = file_from_fixtures("logo.png", "images")
          config_area.general_settings_section.banner_image_uploader.select_image(image_file.path)
          expect(config_area.general_settings_section.banner_image_uploader).to have_uploaded_image

          config_area.general_settings_section.submit

          expect(config_area.general_settings_section).to have_saved_successfully

          expect(SiteSetting.about_banner_image.secure).to eq(false)
        end
      end
    end
  end

  describe "the contact information card" do
    # parity: about.saves-fields-corresponding-site-settings-2
    it "can saves its fields to their corresponding site settings" do
      config_area.visit

      config_area.contact_information_section.community_owner_input.fill_in("awesome owner")
      config_area.contact_information_section.contact_email_input.fill_in("owneremail@owner.com")
      config_area.contact_information_section.contact_url_input.fill_in(
        "https://website.owner.com/blah",
      )

      user_select_kit = config_area.contact_information_section.site_contact_user_selector
      user_select_kit.expand
      user_select_kit.search(admin.username)
      user_select_kit.select_row_by_value(admin.username)
      user_select_kit.collapse

      group_select_kit = config_area.contact_information_section.site_contact_group_selector
      group = admin.groups.first
      group_select_kit.expand
      group_select_kit.search(group.name)
      group_select_kit.select_row_by_value(group.id)
      group_select_kit.collapse

      config_area.contact_information_section.submit
      expect(config_area.contact_information_section).to have_saved_successfully

      expect(SiteSetting.community_owner).to eq("awesome owner")
      expect(SiteSetting.contact_email).to eq("owneremail@owner.com")
      expect(SiteSetting.contact_url).to eq("https://website.owner.com/blah")
      expect(SiteSetting.site_contact_username).to eq(admin.username)
      expect(SiteSetting.site_contact_group_name).to eq(group.id.to_s)
    end
  end

  describe "the your organization card" do
    # parity: about.saves-fields-corresponding-site-settings-3
    it "can saves its fields to their corresponding site settings" do
      config_area.visit

      config_area.your_organization_section.company_name_input.fill_in("lil' company")
      config_area.your_organization_section.company_url_input.fill_in("https://lil.company")

      config_area.your_organization_section.submit
      expect(config_area.your_organization_section).to have_saved_successfully

      expect(SiteSetting.company_name).to eq("lil' company")
      expect(SiteSetting.company_url).to eq("https://lil.company")
    end
  end

  describe "the group listing card" do
    # parity: about.saves-fields-corresponding-site-settings-4
    it "can saves its fields to their corresponding site settings" do
      config_area.visit

      config_area.group_listing_section.groups_input.select("extra3")
      config_area.group_listing_section.initial_members_input.fill_in("3")
      config_area.group_listing_section.order_input.select("alphabetically")
      config_area.group_listing_section.show_description_input.uncheck
      expect(config_area.group_listing_section.show_description_input.value).to eq(false)

      config_area.group_listing_section.submit
      expect(config_area.group_listing_section).to have_saved_successfully

      expect(SiteSetting.about_page_extra_groups).to include(extra_group_3.id.to_s)
      expect(SiteSetting.about_page_extra_groups_initial_members).to eq(3)
      expect(SiteSetting.about_page_extra_groups_order).to eq("alphabetically")
      expect(SiteSetting.about_page_extra_groups_show_description).to eq(false)
    end

    context "with the new select controls" do
      with_select_controls(true)

      it "can saves its fields to their corresponding site settings" do
        config_area.visit

        config_area.group_listing_section.groups_input.select("extra3")
        config_area.group_listing_section.initial_members_input.fill_in("3")
        config_area.group_listing_section.order_input.select("alphabetically")
        config_area.group_listing_section.show_description_input.uncheck
        expect(config_area.group_listing_section.show_description_input.value).to eq(false)

        config_area.group_listing_section.submit
        expect(config_area.group_listing_section).to have_saved_successfully

        expect(SiteSetting.about_page_extra_groups).to include(extra_group_3.id.to_s)
        expect(SiteSetting.about_page_extra_groups_initial_members).to eq(3)
        expect(SiteSetting.about_page_extra_groups_order).to eq("alphabetically")
        expect(SiteSetting.about_page_extra_groups_show_description).to eq(false)
      end
    end
  end

  describe "localized about content" do
    before do
      SiteSetting.allowed_user_locales = "all"
      SiteSetting.content_localization_enabled = true
      SiteSetting.content_localization_supported_locales = "ja"
      SiteSetting.title = "English community"
      SiteSetting.site_description = "English summary"
      SiteSetting.extended_site_description = "English **description**"
      SiteSetting.extended_site_description_cooked =
        PrettyText.markdown(SiteSetting.extended_site_description)
      SiteSetting.community_owner = "English owner"
      SiteSetting.company_name = "English company"
    end

    # parity: about.edit-view-about-page-translations
    it "lets admins edit and view about page translations" do
      config_area.visit

      expect(config_area).to have_language_toolbar

      config_area.select_locale("ja")

      expect(config_area.general_settings_section).to have_no_banner_image_field
      expect(config_area.general_settings_section).to have_no_community_title_field
      expect(config_area).to have_no_contact_information_section
      expect(config_area).to have_no_your_organization_section
      expect(config_area).to have_no_group_listing_section
      expect(config_area).to have_locale_description

      config_area.general_settings_section.community_name_input.fill_in("日本語コミュニティ")
      config_area.general_settings_section.community_summary_input.fill_in("日本語の概要")
      config_area.general_settings_section.community_description_editor.fill_in("日本語の **詳細** 説明")
      config_area.general_settings_section.submit
      expect(config_area.general_settings_section).to have_saved_successfully

      page.refresh
      config_area.select_locale("ja")

      expect(config_area.general_settings_section.community_name_input.value).to eq("日本語コミュニティ")
      expect(config_area.general_settings_section.community_summary_input.value).to eq("日本語の概要")

      sign_in(Fabricate(:user, locale: "ja"))
      about_page.visit

      expect(about_page).to have_header_title("日本語コミュニティ")
      expect(about_page).to have_short_description("日本語の概要")
      expect(about_page).to have_extended_description("日本語の 詳細 説明")
    end

    context "with the new select controls" do
      with_select_controls(true)

      it "saves the translations of the locale picked" do
        config_area.visit
        config_area.select_locale("ja")

        config_area.general_settings_section.community_name_input.fill_in("日本語コミュニティ")
        config_area.general_settings_section.community_summary_input.fill_in("日本語の概要")
        config_area.general_settings_section.submit
        expect(config_area.general_settings_section).to have_saved_successfully

        page.refresh
        config_area.select_locale("ja")

        expect(config_area.general_settings_section.community_name_input.value).to eq("日本語コミュニティ")
        expect(config_area.general_settings_section.community_summary_input.value).to eq("日本語の概要")
      end
    end

    # parity: about.prevents-clearing-required-default-field
    it "prevents clearing a required default field and lets admins clear a translated field" do
      SiteSettingLocalization.create!(setting_name: "title", locale: "ja", value: "日本語コミュニティ")

      config_area.visit

      config_area.general_settings_section.community_name_input.fill_in("")
      config_area.general_settings_section.submit

      expect(config_area.general_settings_section.community_name_input).to have_errors(
        I18n.t("js.form_kit.errors.required"),
      )

      config_area.select_locale("ja")

      expect(config_area.general_settings_section.community_name_input.value).to eq("日本語コミュニティ")

      config_area.general_settings_section.community_name_input.fill_in("")
      config_area.general_settings_section.submit
      expect(config_area.general_settings_section).to have_saved_successfully

      page.refresh
      config_area.select_locale("ja")

      expect(config_area.general_settings_section.community_name_input.value).to eq("")

      about_page.visit(locale: "ja")

      expect(about_page).to have_header_title("English community")
    end
  end

  # parity: about.keeps-language-controls-hidden-content
  it "keeps language controls hidden when content localization is disabled" do
    SiteSetting.content_localization_enabled = false

    config_area.visit

    expect(config_area).to have_no_language_toolbar
  end

  # parity: about.pbc.header-links
  it "links to the public About page and the guide from its header" do
    config_area.visit

    expect(page).to have_css(".d-page-header a[href='/about']")
    expect(page).to have_css(
      ".d-page-header a[href='https://meta.discourse.org/t/understanding-and-customizing-the-about-page/332161']",
    )
  end

  context "with the new admin navigation" do
    let(:form) { PageObjects::Components::FormKit.new(".admin-feature-tab .admin-settings-form") }
    let(:save_bar) { ".d-floating-control-bar" }

    def card_locale
      PageObjects::Components::DNativeSelect.new(
        ".admin-config-area-about__locale-selector-dropdown",
      )
    end

    before { SiteSetting.admin_new_navigation = true }

    it "saves Community's About card from the Save bar" do
      visit("/admin/features/site/about-your-site/community")

      form.field("title").fill_in("My new forum")
      form.field("extended_site_description").fill_in("A **new** description")
      find("#{save_bar} .btn-primary").click

      expect(page).to have_no_css(save_bar)
      expect(SiteSetting.title).to eq("My new forum")
      expect(SiteSetting.extended_site_description).to eq("A **new** description")
      expect(SiteSetting.extended_site_description_cooked).to include("<strong>new</strong>")
    end

    it "saves Organization's company name from the Save bar" do
      visit("/admin/features/site/about-your-site/organization")

      form.field("company_name").fill_in("Kitty Inc.")
      find("#{save_bar} .btn-primary").click

      expect(page).to have_no_css(save_bar)
      expect(SiteSetting.company_name).to eq("Kitty Inc.")
    end

    it "saves a translation of the About card on its own" do
      SiteSetting.allowed_user_locales = "all"
      SiteSetting.content_localization_enabled = true
      SiteSetting.content_localization_supported_locales = "ja"
      SiteSetting.title = "English community"

      visit("/admin/features/site/about-your-site/community")
      card_locale.select("ja")
      form.field("about_translation.title").fill_in("日本語コミュニティ")

      expect(page).to have_no_css(save_bar)

      find(".admin-config-area-about__save-translation").click

      expect(config_area.general_settings_section).to have_saved_successfully
      expect(SiteSettingLocalization.find_by(setting_name: "title", locale: "ja").value).to eq(
        "日本語コミュニティ",
      )
      expect(SiteSetting.title).to eq("English community")

      page.refresh
      card_locale.select("ja")

      expect(form.field("about_translation.title").value).to eq("日本語コミュニティ")
    end
  end
end
