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
  let(:switcher) { PageObjects::Components::LanguageSwitcher.new }

  before do
    SiteSetting.content_localization_supported_locales = "es|ja|fr"
    SiteSetting.content_localization_enabled = true
    SiteSetting.allowed_user_locales = "all"
    SiteSetting.set_locale_from_cookie = true
    SiteSetting.desktop_category_page_style = "categories_boxes"
  end

  def get_category_dropdown(nth)
    selector = ".category-breadcrumb li:nth-child(#{nth}) .category-drop"
    expect(page).to have_css(selector)
    PageObjects::Components::SelectKit.new(selector)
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

    describe "Navigating categories" do
      let(:sidebar) { PageObjects::Components::NavigationMenu::Sidebar.new }
      let(:topic_list) { PageObjects::Components::TopicList.new }
      let(:category_list) { PageObjects::Components::CategoryList.new }

      fab!(:cat_topic) { Fabricate(:topic, category:) }
      fab!(:subcat) do
        Fabricate(
          :category,
          name: "Subcategory",
          description: "A",
          parent_category: category,
          locale: "en",
        ).tap do |category|
          Fabricate(
            :category_localization,
            category:,
            locale: "es",
            name: "Subcategoría",
            description: "Una subcategoría de un padre",
          )
        end
      end
      fab!(:subcat_topic) { Fabricate(:topic, category: subcat) }

      before { SiteSetting.content_localization_language_switcher = "all" }

      shared_examples_for "navigating the site via various category links" do
        it "keeps the translated category name when navigating sidebar" do
          visit("/")
          switcher.select_language("es")

          expect(sidebar).to have_section_link("Solicitudes")
          sidebar.click_section_link("Solicitudes")

          category_dropdown = get_category_dropdown(1)
          expect(category_dropdown).to have_selected_name("Solicitudes")
          expect(category_page.category_box(subcat)).to have_text("Subcategoría")
          expect(category_page.category_box(subcat)).to have_text("Una subcategoría de un padre")
          expect(topic_list.topic(cat_topic)).to have_text("Solicitudes")
          expect(topic_list.topic(subcat_topic)).to have_text("Subcategoría")

          category_page.category_box(subcat).click

          parent_category_dropdown = get_category_dropdown(1)
          sub_category_dropdown = get_category_dropdown(2)
          expect(parent_category_dropdown).to have_selected_name("Solicitudes")
          expect(sub_category_dropdown).to have_selected_name("Subcategoría")
        end

        it "keeps the translated category name when navigating topic filters" do
          visit("/categories")
          switcher.select_language("es")

          expect(category_list.category_box(category)).to have_text("Solicitudes")

          category_list.category_box(category).click
          category_dropdown = get_category_dropdown(1)

          expect(category_dropdown).to have_selected_name("Solicitudes")
          expect(sidebar).to have_section_link("Solicitudes")
          expect(category_page.category_box(subcat)).to have_text("Subcategoría")

          sidebar.click_topics_button

          expect(topic_list.topic(cat_topic)).to have_text("Solicitudes")
        end

        it "keeps the translated category name when navigating category dropdown" do
          visit("/latest")
          switcher.select_language("es")

          category_dropdown = get_category_dropdown(1)

          expect(category_dropdown.component).to have_text(
            I18n.t("js.categories.categories_label", locale: "es"),
          )
          category_dropdown.component.click
          expect(category_dropdown).to be_expanded
          expect(page.find(".select-kit-collection div[data-name='Solicitudes']")).to have_text(
            "Solicitudes",
          )
        end
      end

      describe "for anonymous users" do
        it_behaves_like "navigating the site via various category links"
      end

      describe "for logged in users" do
        shared_examples_for "editing category settings" do
          it "shows the original category name in the category edit page" do
            sign_in(admin)
            visit("/")

            switcher.select_language("es")
            expect(sidebar).to have_section_link("Solicitudes")

            category_page.visit(category)
            category_page.click_edit_category

            expect(find(".edit-category-tab-general input.category-name").value).to eq(
              category.name,
            )
          end
        end

        describe "with lazy loaded categories" do
          before do
            SiteSetting.lazy_load_categories_groups = "#{Group::AUTO_GROUPS[:everyone]}"
            sign_in(admin)
          end

          it_behaves_like "navigating the site via various category links"

          it_behaves_like "editing category settings"
        end

        describe "without lazy loaded categories" do
          before do
            SiteSetting.lazy_load_categories_groups = ""
            sign_in(admin)
          end

          it_behaves_like "navigating the site via various category links"

          it_behaves_like "editing category settings"
        end
      end
    end
  end
end
