# frozen_string_literal: true

describe "New Category" do
  fab!(:admin)
  let(:category_page) { PageObjects::Pages::Category.new }
  let(:category_type_card) { PageObjects::Components::CategoryTypeCard.new }
  let(:composer) { PageObjects::Components::Composer.new }
  let(:form) { PageObjects::Components::FormKit.new(".form-kit") }

  before { sign_in(admin) }

  it "lets the creator start a topic in a new category without a required tag count" do
    category_page.visit_new_category
    form.field("name").fill_in("New Category")
    category_page.save_settings

    expect(page).to have_current_path(%r{\A/c/new-category/\d+\z})
    expect(Category.find_by!(name: "New Category").minimum_required_tags).to eq(0)

    click_button I18n.t("js.category.empty_state.create_topic")

    # TODO (select-kit-replacement-cleanup)
    if SiteSetting.enable_new_select_controls
      expect(composer.category_chooser).to have_name("New Category")
    else
      expect(composer.category_chooser).to have_selected_name("New Category")
    end
  end

  it "keeps the action bar clear of the Powered by Discourse badge" do
    SiteSetting.enable_powered_by_discourse = true

    category_page.visit_new_category
    if page.current_path == "/new-category/setup"
      category_type_card.find_type_card("discussion").click
    end
    form.field("name").fill_in("New Category")

    expect(category_page).to have_changes_banner
    expect(category_page).to have_powered_by_discourse
    expect(category_page.changes_banner_is_clear_of_powered_by_discourse?).to eq(true)
  end
end
