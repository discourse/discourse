# frozen_string_literal: true

describe "Simplified Category Creation" do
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
      locale = SiteSetting.default_locale
      source = locale == "fr" ? "en" : "fr"
      default_name = I18n.t("category_types.discussion.name")
      SiteSetting.content_localization_supported_locales = "#{locale}|#{source}"
      SiteSetting.content_localization_enabled = true
      SiteSetting.lazy_load_categories_groups = ""
      parent = Fabricate(:category, name: default_name, locale: source)
      Fabricate(:category_localization, category: parent, name: "General Chat", locale:)
      child = Fabricate(:category, parent_category: parent, name: "Débat", locale: source)
      Fabricate(:category_localization, category: child, name: default_name, locale:)

      category_page.visit_new_category

      expect(page).to have_current_path("/new-category/general")
      expect(form.field("name").value).to eq("")
      parent_chooser = PageObjects::Components::SelectKit.new(".category-chooser")
      parent_chooser.expand
      parent_chooser.select_row_by_value(parent.id)
      expect(parent_chooser).to have_selected_name("General Chat")
      expect(form.field("name")).to have_value(default_name)
    end

    it "leaves the name blank when a category with that name has not been loaded" do
      SiteSetting.lazy_load_categories_groups = Group::AUTO_GROUPS[:everyone].to_s
      Fabricate(:category, name: I18n.t("category_types.discussion.name").downcase)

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
        expect(page).to have_content(
          I18n.t(
            "js.category.create_with_type",
            typeName: I18n.t("category_types.discussion.title"),
          ),
        )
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
      expect(page).to have_content(
        I18n.t("js.category.create_with_type", typeName: I18n.t("category_types.discussion.title")),
      )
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

  describe "Security Tab" do
    fab!(:private_category) { Fabricate(:private_category, group:) }

    before do
      CategoryGroup.create!(
        category:,
        group: Group.find(Group::AUTO_GROUPS[:everyone]),
        permission_type: CategoryGroup.permission_types[:readonly],
      )
      CategoryGroup.create!(
        category:,
        group:,
        permission_type: CategoryGroup.permission_types[:readonly],
      )
    end

    it "resets security settings when navigating from edit to new category" do
      category_page.visit_general(private_category)
      expect(page).to have_css(".group-chooser")

      category_page.visit_new_category
      expect(page).to have_no_css(".group-chooser")
    end

    it "removes a group permission" do
      category_page.visit_security(category)

      category_permission_row.remove_group_permission(group.name)
      category_page.save_settings

      expect(category.reload.category_groups.map(&:group_id)).not_to include(group.id)
    end

    it "modifies a group permission (toggle reply)" do
      category_page.visit_security(category)

      category_permission_row.toggle_group_permission(group.name, "reply")
      category_page.save_settings

      expect(category.reload.category_groups.find_by(group:).permission_type).to eq(
        CategoryGroup.permission_types[:create_post],
      )
    end
  end

  describe "Moderation Tab" do
    it "creates a category with a group-based posting review mode" do
      category_page.visit_new_category

      form.field("name").fill_in("Review Test")
      category_page.toggle_advanced_settings
      find(".edit-category-moderation a").click

      category_page.topic_posting_review_mode_chooser(simplified: true).expand
      category_page.topic_posting_review_mode_chooser(simplified: true).select_row_by_value(
        "everyone_except",
      )

      category_page.save_settings
      expect(category_page).to have_posting_review_groups_error

      category_page.topic_posting_review_group_chooser(simplified: true).expand
      category_page.topic_posting_review_group_chooser(simplified: true).select_row_by_value(
        group.id,
      )

      category_page.save_settings
      expect(category_page).to have_no_posting_review_groups_error

      created_category = Category.find_by(name: "Review Test")
      category_page.visit_moderation(created_category)
      expect(category_page).to have_topic_posting_review_mode("everyone_except", simplified: true)
      expect(category_page).to have_topic_posting_review_groups(group, simplified: true)
    end

    it "allows selecting 'everyone' mode" do
      category_page.visit_moderation(category)

      category_page.topic_posting_review_mode_chooser(simplified: true).expand
      category_page.topic_posting_review_mode_chooser(simplified: true).select_row_by_value(
        "everyone",
      )
      category_page.save_settings

      category_page.visit_moderation(category)
      expect(category_page).to have_topic_posting_review_mode("everyone", simplified: true)
    end

    it "allows selecting 'everyone_except' mode with groups" do
      category_page.visit_moderation(category)

      category_page.topic_posting_review_mode_chooser(simplified: true).expand
      category_page.topic_posting_review_mode_chooser(simplified: true).select_row_by_value(
        "everyone_except",
      )

      category_page.save_settings
      expect(category_page).to have_posting_review_groups_error

      category_page.topic_posting_review_group_chooser(simplified: true).expand
      category_page.topic_posting_review_group_chooser(simplified: true).select_row_by_value(
        group.id,
      )

      category_page.save_settings

      category_page.visit_moderation(category)
      expect(category_page).to have_no_posting_review_groups_error
      expect(category_page).to have_topic_posting_review_mode("everyone_except", simplified: true)
      expect(category_page).to have_topic_posting_review_groups(group, simplified: true)
    end
  end

  describe "Images Tab" do
    before do
      SiteSetting.authorized_extensions = ""
      SiteSetting.authorized_extensions_for_staff = "jpg|jpeg|png"
    end

    it "sets default view to latest and uploads a category logo" do
      category_page.visit_appearance(category)

      form.field("default_view").select("latest")
      category_page.save_settings

      expect(category.reload.default_view).to eq("latest")

      attach_file(
        "category-logo-uploader__input",
        Rails.root.join("spec/fixtures/images/logo.png"),
        make_visible: true,
      )
      expect(page).to have_css("#category-logo-uploader.has-image")
      category_page.save_settings

      expect(category.reload.uploaded_logo).to be_present
    end
  end

  describe "Tags Tab" do
    fab!(:tag1) { Fabricate(:tag, name: "tag1") }
    fab!(:tag_group) { Fabricate(:tag_group, name: "My Group") }

    let(:allowed_tag_groups_chooser) do
      PageObjects::Components::SelectKit.new("#category-allowed-tag-groups")
    end

    before do
      SiteSetting.tagging_enabled = true
      tag_group.tags = [tag1]
      tag_group.save!
    end

    it "restricts allowed tags, sets minimum required tags, and sets required tag groups" do
      category_page.visit_tags(category)

      form.field("allowed_tags").select("tag1")
      category_page.save_settings

      expect(category.reload.tags.map(&:name)).to include("tag1")

      category_page.visit_tags(category)

      expect(form.field("allowed_tags")).to have_selected_names("tag1")

      form.field("minimum_required_tags").fill_in("2")
      category_page.save_settings

      expect(category.reload.minimum_required_tags).to eq(2)

      allowed_tag_groups_chooser.expand
      allowed_tag_groups_chooser.select_row_by_name("My Group")
      allowed_tag_groups_chooser.collapse
      category_page.save_settings

      expect(category.reload.tag_groups.map(&:name)).to include("My Group")

      category_page.visit_tags(category)

      expect(allowed_tag_groups_chooser).to have_selected_names("My Group")
    end
  end
end
