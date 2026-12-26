# frozen_string_literal: true

describe "Category Localizations" do
  with_select_controls(false)

  fab!(:admin)
  fab!(:category) do
    Fabricate(
      :category,
      name: "Feature Requests",
      slug: "feature-requests",
      topic_count: 1234,
      subcategory_list_style: "boxes",
      show_subcategory_list: true,
      locale: "en",
    )
  end
  let(:category_page) { PageObjects::Pages::Category.new }
  let(:form) { PageObjects::Components::FormKit.new("form") }

  before do
    SiteSetting.content_localization_supported_locales = "es|ja|fr"
    SiteSetting.content_localization_enabled = true
    SiteSetting.allowed_user_locales = "all"
    SiteSetting.set_locale_from_cookie = true
    SiteSetting.desktop_category_page_style = "categories_boxes"
  end

  context "when content localization setting is disabled" do
    before { SiteSetting.content_localization_enabled = false }

    it "hides the localization tab" do
      sign_in(admin)

      category_page.visit_settings(category)
      expect(category_page).to have_no_setting_tab("localizations")
    end
  end

  context "when content localization setting is enabled" do
    fab!(:category_localization) { Fabricate(:category_localization, category:, locale: "ja") }
    fab!(:category_localization) do
      Fabricate(
        :category_localization,
        category:,
        locale: "es",
        name: "Solicitudes",
        description: "Discusiones sobre las solicitudes de todos los gatos",
      )
    end

    before do
      SiteSetting.content_localization_enabled = true
      SiteSetting.content_localization_allowed_groups = Group::AUTO_GROUPS[:everyone]

      if SiteSetting.client_settings.exclude?(:available_content_localization_locales)
        SiteSetting.client_settings << :available_content_localization_locales
      end
    end

    describe "Category Settings" do
      before { sign_in(admin) }

      it "shows the localization tab" do
        category_page.visit_settings(category)
        expect(category_page).to have_setting_tab("localizations")
      end

      it "shows an unset locale and persists setting and clearing the category locale" do
        category_without_locale = Fabricate(:category, locale: nil)
        category_page.visit_edit_localizations(category_without_locale)

        expect(form.field("locale")).to have_no_value

        form.field("locale").select("ja")
        category_page.save_settings

        page.refresh
        expect(form.field("locale")).to have_value("ja")

        form.field("locale").select_none
        category_page.save_settings
        page.refresh
        expect(form.field("locale")).to have_no_value
      end

      describe "when editing a category with no category localizations" do
        fab!(:mono_category, :category)

        it "offers a hint before the user adds and saves localizations" do
          category_page.visit_edit_localizations(mono_category)
          expect(form).to have_an_alert(I18n.t("js.category.localization.hint"))

          category_page.find(".edit-category-tab-localizations .add-localization").click
          form.field("localizations.0.locale").select("es")
          form.field("localizations.0.name").fill_in("Solicitud de función")
          form.field("localizations.0.description").fill_in(
            "Solicitar nuevas funcionalidades en esta categoría",
          )
          category_page.find(".edit-category-tab-localizations .add-localization").click
          form.field("localizations.1.locale").select("fr")
          form.field("localizations.1.name").fill_in("Demande de fonctionnalité")
          form.field("localizations.1.description").fill_in(
            "Demander de nouvelles fonctionnalités dans cette catégorie",
          )
          category_page.save_settings
          page.refresh

          expect(CategoryLocalization.where(category_id: mono_category.id).count).to eq(2)
          expect(
            CategoryLocalization.where(category_id: mono_category.id, locale: "es").count,
          ).to eq(1)
          expect(
            CategoryLocalization.where(category_id: mono_category.id, locale: "fr").count,
          ).to eq(1)
          expect(
            CategoryLocalization.where(category_id: mono_category.id, locale: "es").first.name,
          ).to eq("Solicitud de función")
          expect(
            CategoryLocalization.where(category_id: mono_category.id, locale: "fr").first.name,
          ).to eq("Demande de fonctionnalité")
          expect(
            CategoryLocalization
              .where(category_id: mono_category.id, locale: "es")
              .first
              .description,
          ).to eq("Solicitar nuevas funcionalidades en esta categoría")
          expect(
            CategoryLocalization
              .where(category_id: mono_category.id, locale: "fr")
              .first
              .description,
          ).to eq("Demander de nouvelles fonctionnalités dans cette catégorie")
        end
      end

      describe "when editing a category with localizations" do
        it "loads the saved locale and lets the user delete a localization" do
          expect(CategoryLocalization.where(category_id: category.id).count).to eq(2)
          category_page.visit_edit_localizations(category)

          expect(form.field("locale")).to have_value("en")
          expect(category_page).to have_selector(
            ".edit-category-tab-localizations .form-kit__collection .form-kit__row",
            count: 2,
          )
          expect(
            2.times.map { |index| form.field("localizations.#{index}.locale").value },
          ).to contain_exactly("es", "ja")

          page.find(".edit-category-tab-localizations .remove-localization", match: :first).click
          category_page.save_settings
          page.refresh

          expect(CategoryLocalization.where(category_id: category.id).count).to eq(1)
          expect(category_page).to have_selector(
            ".edit-category-tab-localizations .form-kit__collection .form-kit__row",
            count: 1,
          )
        end
      end
    end
  end
end
