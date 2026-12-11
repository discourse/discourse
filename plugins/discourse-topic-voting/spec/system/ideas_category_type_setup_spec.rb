# frozen_string_literal: true

RSpec.describe "Ideas Category Type Setup" do
  fab!(:admin)

  let(:category_page) { PageObjects::Pages::Category.new }
  let(:form) { PageObjects::Components::FormKit.new(".form-kit") }
  let(:category_type_card) { PageObjects::Components::CategoryTypeCard.new }
  let(:banner) { PageObjects::Components::DFloatingControlBar.new }
  let(:dialog) { PageObjects::Components::Dialog.new }
  let(:toast) { PageObjects::Components::Toasts.new }

  let(:ideas_name) { I18n.t("category_types.ideas.name") }
  let(:ideas_title) { I18n.t("category_types.ideas.title") }

  before { sign_in(admin) }

  it "works with correct defaults and configures site settings and category setting automatically" do
    visit("/new-category/setup")
    category_type_card.find_type_card("ideas").click
    expect(page).to have_content(I18n.t("js.category.create_with_type", typeName: ideas_title))

    expect(form.field("name").value).to eq(ideas_name)
    expect(category_page).to have_style_icon("lightbulb")

    expect(banner).to be_visible
    banner.click_save

    expect(page).to have_current_path(%r{\A/c/#{Slug.for(ideas_name)}/\d+\z})
    expect(SiteSetting.topic_voting_enabled).to eq(true)
    category = Category.find_by(name: ideas_name)
    expect(Category.can_vote?(category.id)).to eq(true)
  end

  it "can remove the ideas type picked on the setup screen while creating a category" do
    visit("/new-category/setup")
    category_type_card.find_type_card("ideas").click
    expect(page).to have_content(I18n.t("js.category.create_with_type", typeName: ideas_title))

    form.field("name").fill_in("No longer ideas")

    category_page.toggle_advanced_settings

    category_type_selector = PageObjects::Components::DMenu.new(".category-type-selector")
    category_type_selector.remove_selected_option(ideas_name)
    banner.click_save

    expect(page).to have_current_path(%r{\A/c/no-longer-ideas/\d+\z})
    category = Category.find_by(name: "No longer ideas")
    expect(category.category_types.keys).to eq(%i[discussion])
    expect(Category.can_vote?(category.id)).to eq(false)
  end

  context "when a related site setting has been customized" do
    before { SiteSetting.topic_voting_tl0_vote_limit = 10 }

    it "prefills the customized value and keeps it when creating an ideas category" do
      visit("/new-category/setup")
      category_type_card.find_type_card("ideas").click
      find(".edit-category-ideas").click

      expect(form.field("category_type_site_settings.topic_voting_tl0_vote_limit").value).to eq(
        "10",
      )

      banner.click_save
      expect(page).to have_current_path(%r{\A/c/#{Slug.for(ideas_name)}/\d+\z})

      expect(SiteSetting.topic_voting_tl0_vote_limit).to eq(10)
      expect(
        UserHistory.where(
          action: UserHistory.actions[:change_site_setting],
          subject: "topic_voting_tl0_vote_limit",
        ),
      ).to be_empty
    end
  end

  context "when there is an ideas category already configured" do
    fab!(:category) do
      Fabricate(:category).tap do |category|
        DiscourseTopicVoting::Categories::Types::Ideas.configure_category(
          category,
          guardian: admin.guardian,
        )
      end
    end

    it "suggests the available name and card icon for another category of this type" do
      visit("/new-category/setup")
      category_type_card.find_type_card("ideas").click

      expect(page).to have_content(I18n.t("js.category.create_with_type", typeName: ideas_title))
      expect(form.field("name").value).to eq(ideas_name)
      expect(category_page).to have_style_icon("lightbulb")
    end

    it "hides limit fields when limits are turned off and lets the admin save voter visibility" do
      visit("/c/#{category.slug}/edit/ideas")

      expect(form.field("category_type_site_settings.topic_voting_show_who_voted").value).to eq(
        true,
      )
      expect(form).to have_field_with_name(
        "category_type_site_settings.topic_voting_tl0_vote_limit",
      )
      expect(form).to have_field_with_name(
        "category_type_site_settings.topic_voting_alert_votes_left",
      )

      form.field("category_type_site_settings.topic_voting_enable_vote_limits").toggle
      expect(form).to have_no_field_with_name(
        "category_type_site_settings.topic_voting_tl0_vote_limit",
      )
      expect(form).to have_no_field_with_name(
        "category_type_site_settings.topic_voting_alert_votes_left",
      )

      form.field("category_type_site_settings.topic_voting_enable_vote_limits").toggle
      expect(form).to have_field_with_name(
        "category_type_site_settings.topic_voting_tl0_vote_limit",
      )
      form.field("category_type_site_settings.topic_voting_show_who_voted").toggle

      banner.click_save
      expect(toast).to have_success(I18n.t("js.saved"))

      expect(SiteSetting.topic_voting_show_who_voted).to eq(false)
    end
  end

  context "when visiting the Ideas tab for a non-ideas category" do
    fab!(:category)

    it "shows the not ideas type message" do
      visit("/c/#{category.slug}/edit/ideas")
      expect(page).to have_content(
        I18n.t("js.category.unknown_category_type_description", categoryType: "ideas"),
      )
    end
  end
end
