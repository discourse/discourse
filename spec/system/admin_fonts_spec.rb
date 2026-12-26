# frozen_string_literal: true

describe "Admin Fonts Page" do
  fab!(:admin)

  let(:fonts_page) { PageObjects::Pages::AdminFonts.new }
  let(:modal) { PageObjects::Modals::Base.new }

  before { sign_in(admin) }

  describe "fonts" do
    # parity: fonts.change-fonts
    it "allows an admin to change the site's base font and heading font" do
      fonts_page.visit
      fonts_page.form.select_font("base", "helvetica")

      expect(fonts_page.form).to have_no_font("heading", "JetBrains Mono")
      fonts_page.form.show_more_fonts("heading")
      fonts_page.form.select_font("heading", "jet-brains-mono")

      fonts_page.form.submit
      expect(fonts_page.form).to have_saved_successfully

      expect(page.find("html")["style"]).to include(
        "font-family: Helvetica; --heading-font-family: JetBrains Mono",
      )

      fonts_page.visit
      expect(fonts_page.form.active_font("base")).to eq("Helvetica")
      expect(fonts_page.form.active_font("heading")).to eq("JetBrains Mono")
    end

    # parity: fonts.text-size.new-users
    it "allows an admin to change default text size and does not update existing users preferences" do
      Jobs.run_immediately!
      fonts_page.visit
      expect(page).to have_css("html.text-size-normal")
      fonts_page.form.select_default_text_size("larger")

      fonts_page.form.submit
      expect(modal).to be_open
      expect(modal.header).to have_content(
        I18n.t("admin_js.admin.config.fonts.backfill_modal.title"),
      )
      modal.close
      expect(modal).to be_closed
      expect(fonts_page.form).to have_saved_successfully

      expect(page.find("html")["class"]).to include("text-size-larger")

      visit "/"
      expect(page).to have_css("html.text-size-normal")
    end

    # parity: fonts.text-size.backfill
    it "allows an admin to change default text size and updates existing users preferences" do
      Jobs.run_immediately!
      fonts_page.visit
      expect(page).to have_css("html.text-size-normal")
      fonts_page.form.select_default_text_size("larger")

      fonts_page.form.submit
      expect(modal).to be_open
      expect(modal.header).to have_content(
        I18n.t("admin_js.admin.config.fonts.backfill_modal.title"),
      )
      modal.click_primary_button
      expect(modal).to be_closed
      expect(fonts_page.form).to have_saved_successfully

      visit "/"
      expect(page).to have_css("html.text-size-larger")
    end
  end

  describe "in the Appearance › Branding › Fonts tab" do
    before { SiteSetting.admin_new_navigation = true }

    it "saves the fonts in place, and today's URL opens the tab" do
      fonts_page.visit

      expect(page).to have_current_path("/admin/features/appearance/branding/fonts")
      expect(page).to have_css(".admin-feature-tab__page-embed .admin-fonts-form")
      expect(page).to have_no_css(".admin-feature-tab [data-setting='base_font']")

      fonts_page.form.select_font("base", "helvetica")
      fonts_page.form.submit

      expect(fonts_page.form).to have_saved_successfully
      expect(SiteSetting.base_font).to eq("helvetica")
    end
  end
end
