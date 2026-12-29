# frozen_string_literal: true

describe "Admin Site Texts Page" do
  fab!(:admin)

  let(:site_texts_page) { PageObjects::Pages::AdminSiteTexts.new }

  before { sign_in(admin) }

  after { I18n.reload! }

  # parity: site-texts.search
  # parity: site-texts.search.locale
  # parity: site-texts.load-more
  it "lets an admin search client and server texts across locales and load more results" do
    site_texts_page.visit
    site_texts_page.search("skip to main content")
    expect(site_texts_page).to have_translation_key("js.skip_to_main_content")
    expect(site_texts_page).to have_translation_value(I18n.t("js.skip_to_main_content"))

    site_texts_page.search("js.skip_to_main_content")
    expect(site_texts_page).to have_highlighted_translation_key("js.skip_to_main_content")
    expect(site_texts_page).to have_translation_key("js.skip_to_main_content")
    expect(site_texts_page).to have_translation_value(I18n.t("js.skip_to_main_content"))

    site_texts_page.search("Something went wrong updating theme")
    expect(site_texts_page).to have_translation_key("themes.other_error")
    expect(site_texts_page).to have_translation_value(I18n.t("themes.other_error"))

    site_texts_page.search("themes.other_error")
    expect(site_texts_page).to have_highlighted_translation_key("themes.other_error")
    expect(site_texts_page).to have_translation_key("themes.other_error")
    expect(site_texts_page).to have_translation_value(I18n.t("themes.other_error"))

    site_texts_page.search("skip to main content")
    expect(site_texts_page).to have_translation_key("js.skip_to_main_content")
    expect(site_texts_page).to have_translation_value(I18n.t("js.skip_to_main_content"))

    site_texts_page.toggle_only_show_results_in_selected_locale
    site_texts_page.select_locale("it")
    expect(site_texts_page).to have_translation_key("js.skip_to_main_content")
    expect(site_texts_page).to have_translation_value(
      I18n.t("js.skip_to_main_content", locale: "it"),
    )

    site_texts_page.click_replace_text_button
    expect(page.all(".d-modal label span").map(&:text)).to eq(["Uncategorized"])
    page.send_keys(:escape)
    expect(page).to have_no_css(".d-modal")

    site_texts_page.toggle_only_show_results_in_selected_locale
    site_texts_page.search("themes.other_error")
    expect(site_texts_page).to have_translation_key("themes.other_error")
    expect(page).to have_no_css(".site-text", text: "js.skip_to_main_content")

    site_texts_page.search("Passa al contenuto principale")
    expect(site_texts_page).to have_translation_key("js.skip_to_main_content")
    expect(site_texts_page).to have_translation_value(
      I18n.t("js.skip_to_main_content", locale: "it"),
    )

    site_texts_page.search("js.skip_to_main_content")
    expect(site_texts_page).to have_highlighted_translation_key("js.skip_to_main_content")
    expect(site_texts_page).to have_translation_key("js.skip_to_main_content")
    expect(site_texts_page).to have_translation_value(
      I18n.t("js.skip_to_main_content", locale: "it"),
    )

    site_texts_page.select_locale("en")
    site_texts_page.search("e")
    expect(page).to have_css(".site-text", minimum: 50)
    initial_count = page.all(".site-text").count

    page.execute_script("window.scrollTo(0, document.body.scrollHeight)")
    expect(page).to have_css(".site-text", minimum: initial_count + 1)
  end

  # parity: site-texts.filter.overridden
  # parity: site-texts.filter.outdated
  # parity: site-texts.edit
  it "filters overridden and outdated translations and allows editing a translation string" do
    site_texts_page.visit
    site_texts_page.search("skip")
    site_texts_page.toggle_only_show_overridden
    expect(page).to have_css(".site-text", count: 0)

    site_texts_page.toggle_only_show_overridden
    site_texts_page.toggle_only_show_outdated
    expect(page).to have_css(".site-text", count: 0)

    site_texts_page.toggle_only_show_outdated
    site_texts_page.search("skip to main content")
    site_texts_page.edit_translation("js.skip_to_main_content")
    site_texts_page.override_translation("Some overridden value")

    site_texts_page.visit
    site_texts_page.search("skip")
    expect(site_texts_page).to have_translation_value("Some overridden value")
    expect(
      TranslationOverride.exists?(
        translation_key: "js.skip_to_main_content",
        value: "Some overridden value",
      ),
    ).to eq(true)

    site_texts_page.toggle_only_show_overridden
    expect(page).to have_css(".site-text", count: 1)
    expect(site_texts_page).to have_translation_key("js.skip_to_main_content")

    site_texts_page.toggle_only_show_overridden
    site_texts_page.toggle_only_show_outdated
    expect(page).to have_css(".site-text", count: 0)
    site_texts_page.toggle_only_show_outdated

    TranslationOverride.find_by!(
      locale: "en",
      translation_key: "js.skip_to_main_content",
    ).update_column(:status, TranslationOverride.statuses[:outdated])
    I18n.reload!

    site_texts_page.visit
    site_texts_page.search("skip")
    site_texts_page.toggle_only_show_outdated
    expect(page).to have_css(".site-text", count: 1)
    expect(site_texts_page).to have_translation_key("js.skip_to_main_content")
  end

  # parity: site-texts.component-translation
  it "can filter, edit, and revert a component translation in the selected language" do
    theme = Fabricate(:theme, component: true, enabled: false)
    duplicate = Fabricate(:theme, component: true, name: theme.name)
    theme.set_field(
      target: :translations,
      name: "en",
      value: "en:\n  resource_intro: Explore resources",
    )
    theme.set_field(
      target: :translations,
      name: "it",
      value: "it:\n  resource_intro: Esplora le risorse",
    )
    theme.save!
    key = "js.theme_translations.#{theme.id}.resource_intro"

    site_texts_page.visit
    expect(site_texts_page).to have_no_theme_filter
    site_texts_page.open_theme_filter
    expect(site_texts_page).to have_theme_option(theme, disabled: true)
    expect(site_texts_page).to have_theme_option(duplicate)
    page.send_keys(:escape)
    site_texts_page.select_theme(theme)
    site_texts_page.select_locale("it")
    site_texts_page.search("resource_intro")
    expect(site_texts_page).to have_translation_value("Esplora le risorse")
    expect(page).to have_current_path(
      "/admin/customize/site_texts?locale=it&q=resource_intro&theme_id=#{theme.id}",
    )
    page.refresh
    expect(site_texts_page).to have_translation_key(key)
    expect(site_texts_page).to have_selected_theme(theme)

    site_texts_page.edit_translation(key, locale: "it", theme_id: theme.id)
    site_texts_page.override_translation("Le nostre risorse")
    site_texts_page.back_to_results
    expect(page).to have_current_path(
      "/admin/customize/site_texts?locale=it&q=resource_intro&theme_id=#{theme.id}",
    )
    expect(site_texts_page).to have_translation_value("Le nostre risorse")
    page.refresh
    expect(site_texts_page).to have_translation_value("Le nostre risorse")

    site_texts_page.edit_translation(key, locale: "it", theme_id: theme.id)
    site_texts_page.revert_translation
    site_texts_page.back_to_results
    expect(site_texts_page).to have_translation_value("Esplora le risorse")
    site_texts_page.reset_filters
    expect(site_texts_page).to have_all_site_texts_selected
    expect(page).to have_current_path("/admin/customize/site_texts?locale=it&q=resource_intro")
  end
end
