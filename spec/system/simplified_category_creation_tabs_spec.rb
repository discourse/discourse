# frozen_string_literal: true

describe "Simplified Category Creation - additional tabs" do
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
