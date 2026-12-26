# frozen_string_literal: true

describe "Simplified Category Creation" do
  with_select_controls(false)

  fab!(:admin)
  fab!(:group)
  fab!(:category)

  let(:category_page) { PageObjects::Pages::Category.new }
  let(:form) { PageObjects::Components::FormKit.new(".form-kit") }
  let(:category_type_card) { PageObjects::Components::CategoryTypeCard.new }
  let(:category_permission_row) { PageObjects::Components::CategoryPermissionRow.new }
  let(:toasts) { PageObjects::Components::Toasts.new }

  before { sign_in(admin) }

  describe "Selecting category type when setting up a new category" do
    it "checks stored names under each parent even when the site displays translations" do
      SiteSetting.content_localization_supported_locales = "en|fr"
      SiteSetting.content_localization_enabled = true
      SiteSetting.lazy_load_categories_groups = ""
      parent = Fabricate(:category, name: "Discussion", locale: "fr")
      Fabricate(:category_localization, category: parent, name: "General Chat", locale: "en")
      child = Fabricate(:category, parent_category: parent, name: "Débat", locale: "fr")
      Fabricate(:category_localization, category: child, name: "Discussion", locale: "en")

      category_page.visit_new_category

      expect(page).to have_current_path("/new-category/general")
      expect(form.field("name").value).to eq("")
      parent_chooser = PageObjects::Components::SelectKit.new(".category-chooser")
      parent_chooser.expand
      parent_chooser.select_row_by_value(parent.id)
      expect(parent_chooser).to have_selected_name("General Chat")
      expect(form.field("name")).to have_value("Discussion")
    end

    it "leaves the name blank when a category with that name has not been loaded" do
      SiteSetting.lazy_load_categories_groups = Group::AUTO_GROUPS[:everyone].to_s
      Fabricate(:category, name: "discussion")

      category_page.visit_new_category

      expect(page).to have_current_path("/new-category/general")
      expect(form.field("name").value).to eq("")
    end

    context "when multiple types are available" do
      class MockCategoryType < ::Categories::Types::Base
        type_id :mock_type

        class << self
          def category_matches?(category)
            true
          end

          def find_matches
            Category.none
          end
        end
      end

      before { Categories::TypeRegistry.register(MockCategoryType) }
      after { Categories::TypeRegistry.reset! }

      it "shows the category type selection cards" do
        visit("/new-category/setup")

        expect(category_type_card).to have_type_card("mock_type")
        expect(category_type_card).to have_type_card("discussion")

        accent = category_type_card.icon_color("discussion")
        category_type_card.find_type_card("discussion").click
        expect(category_page).to have_style_icon("paragraph", color: accent)
        expect(page).to have_content(I18n.t("js.category.create_with_type", typeName: "discussion"))
        expect(page).to have_current_path("/new-category/general")
      end

      it "keeps the category type tab open when collapsing advanced settings" do
        category_page.visit_new_category
        category_type_card.find_type_card("mock_type").click
        find(".edit-category-mock_type a").click
        category_page.toggle_advanced_settings
        expect(page).to have_css(".edit-category-security")

        category_page.toggle_advanced_settings

        expect(page).to have_no_css(".edit-category-security")
        expect(page).to have_current_path("/new-category/mock_type")
      end
    end
  end

  describe "General Tab" do
    it "skips type selection when only discussion is available and creates a category with name and color" do
      category_page.visit_new_category
      expect(page).to have_current_path("/new-category/general")
      expect(page).to have_content(I18n.t("js.category.create_with_type", typeName: "discussion"))
      expect(page).to have_no_css(".category-type-selector")

      form.field("name").fill_in("Test Category")
      category_page.set_style_color("FF5733")
      category_page.save_settings

      expect(page).to have_no_current_path("/new-category/general")
      created_category = Category.find_by(name: "Test Category")
      expect(created_category).to be_present
      expect(created_category.color).to eq("ff5733")
    end

    it "rejects invalid color, saves the name and corrected color, then shows advanced tabs" do
      category_page.visit_general(category)

      category_page.set_style_color("GGGGGG")
      category_page.save_settings

      expect(form.field("style_type")).to have_errors(
        I18n.t("js.category.color_validations.non_hexdecimal"),
      )

      category_page.set_style_color(category.color)

      form.field("name").fill_in("Updated Name")
      category_page.save_settings

      expect(toasts).to have_success(I18n.t("js.saved"))
      expect(category.reload.name).to eq("Updated Name")
      toasts.close_button.click
      expect(toasts).to have_no_message

      category_page.set_style_color("123ABC")
      category_page.save_settings

      expect(toasts).to have_success(I18n.t("js.saved"))
      expect(category.reload.color).to eq("123abc")

      category_page.toggle_advanced_settings
      expect(page).to have_css(".edit-category-security")
      expect(page).to have_css(".edit-category-settings")
    end

    it "selects a parent category" do
      parent_category = Fabricate(:category, name: "Parent")
      category_page.visit_general(category)

      parent_chooser = PageObjects::Components::SelectKit.new(".category-chooser")
      parent_chooser.expand
      parent_chooser.select_row_by_value(parent_category.id)
      category_page.save_settings

      expect(toasts).to have_success(I18n.t("js.saved"))
      expect(category.reload.parent_category_id).to eq(parent_category.id)
    end

    it "switches to group restricted visibility" do
      category_page.visit_general(category)

      form.choose_conditional("group_restricted")

      group_chooser = PageObjects::Components::SelectKit.new(".group-chooser")
      group_chooser.expand
      group_chooser.select_row_by_value(group.id)
      group_chooser.collapse
      category_page.save_settings

      expect(category.reload.category_groups.map(&:group_id)).to include(group.id)
    end

    it "shows a warning instead of visibility options for a special category" do
      category.set_permissions(staff: :full)
      category.save!
      SiteSetting.staff_category_id = category.id

      category_page.visit_general(category)

      expect(page).to have_content(I18n.t("js.category.special_warning"))
      expect(page).to have_no_css("input.form-kit__control-radio[value='group_restricted']")

      form.field("name").fill_in("Renamed staff")
      category_page.save_settings

      expect(category.reload.name).to eq("Renamed staff")

      category_page.visit_security(category)

      expect(page).to have_content(I18n.t("js.category.special_warning"))
      expect(page).to have_no_content(I18n.t("js.category.permissions.specific_groups_have_access"))
    end

    it "preserves permission types when adding a new access group on general tab" do
      group2 = Fabricate(:group)

      category_page.visit_new_category

      form.field("name").fill_in("Permission Test")
      form.choose_conditional("group_restricted")

      group_chooser = PageObjects::Components::SelectKit.new(".group-chooser")
      group_chooser.expand
      group_chooser.select_row_by_value(group.id)
      group_chooser.collapse

      category_page.toggle_advanced_settings
      find(".edit-category-security a").click
      category_permission_row.toggle_group_permission(group.name, "reply")

      find(".edit-category-general a").click
      group_chooser.expand
      group_chooser.select_row_by_value(group2.id)
      group_chooser.collapse

      find(".edit-category-security a").click

      expect(page).to have_no_css(
        "#{category_permission_row.group_permission_row_selector(group.name)} .reply-granted",
      )
    end

    it "switches to private and shows inherited groups when selecting a restricted parent" do
      restricted_parent =
        Fabricate(:category, name: "Restricted Parent", permissions: { group.name => :full })

      category_page.visit_new_category

      parent_chooser = PageObjects::Components::SelectKit.new(".category-chooser")
      parent_chooser.expand
      parent_chooser.select_row_by_value(restricted_parent.id)

      expect(page).to have_css(".group-chooser")

      group_chooser = PageObjects::Components::SelectKit.new(".group-chooser")
      expect(group_chooser).to have_selected_name(group.name)
    end

    it "lets an admin switch from a short description to a new About topic" do
      category_page.visit_general(Fabricate(:category, description_mode: :simple))

      form.field("description_mode").select("topic")
      expect(page).to have_content(I18n.t("js.category.description_mode.topic_after_save"))

      category_page.save_settings
      expect(page).to have_button(I18n.t("js.category.description_mode.edit_topic"))
      expect(page).to have_no_content(I18n.t("js.category.description_mode.topic_after_save"))

      page.refresh
      expect(form.field("description_mode")).to have_value("topic")
      expect(page).to have_content(I18n.t("js.category.description_mode.topic_help"))
    end

    it "opens the About topic with its first post ready to edit" do
      category_with_definition = Fabricate(:category_with_definition)
      composer = PageObjects::Components::Composer.new
      category_page.visit_general(category_with_definition)

      click_button I18n.t("js.category.description_mode.edit_topic")

      expect(page).to have_current_path(category_with_definition.topic_url)
      expect(composer).to be_opened
      expect(composer).to have_value(category_with_definition.topic.first_post.raw)
    end

    it "opens the About topic composer after confirming unsaved settings can be discarded" do
      category_with_definition = Fabricate(:category_with_definition)
      composer = PageObjects::Components::Composer.new
      dialog = PageObjects::Components::Dialog.new
      category_page.visit_general(category_with_definition)
      form.field("name").fill_in("Unsaved category name")

      click_button I18n.t("js.category.description_mode.edit_topic")
      expect(dialog).to have_content(I18n.t("js.form_kit.dirty_form"))
      dialog.click_yes

      expect(page).to have_current_path(category_with_definition.topic_url)
      expect(composer).to be_opened
    end
  end
end
