# frozen_string_literal: true

RSpec.describe "Events Category Type Setup" do
  fab!(:admin)

  let(:category_page) { PageObjects::Pages::Category.new }
  let(:form) { PageObjects::Components::FormKit.new(".form-kit") }
  let(:category_type_card) { PageObjects::Components::CategoryTypeCard.new }
  let(:banner) { PageObjects::Components::DFloatingControlBar.new }
  let(:toast) { PageObjects::Components::Toasts.new }

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
    sign_in(admin)
  end

  it "preloads defaults and configures site settings + calendar_categories on save" do
    visit("/new-category/setup")
    category_type_card.find_type_card("events").click
    expect(page).to have_content(I18n.t("js.category.create_with_type", typeName: "events"))

    expect(form.field("name").value).to eq("Events")
    expect(category_page).to have_style_icon("calendar-days")

    expect(banner).to be_visible
    banner.click_save

    expect(page).to have_current_path(%r{\A/c/events/\d+\z})
    expect(SiteSetting.discourse_events_enabled).to eq(true)
    expect(SiteSetting.discourse_post_event_enabled).to eq(true)

    category = Category.find_by(name: "Events")
    expect(SiteSetting.events_calendar_categories.split("|")).to include(category.id.to_s)
    expect(SiteSetting.calendar_categories).to include(
      "categoryId=#{category.id};weekends=true;defaultView=month",
    )
  end

  context "when there is an events category already configured" do
    fab!(:category)

    before do
      DiscourseEvents::Categories::Types::Events.configure_category(
        category,
        guardian: admin.guardian,
      )
    end

    it "suggests the available name and card icon for another category of this type" do
      visit("/new-category/setup")
      category_type_card.find_type_card("events").click

      expect(page).to have_content(I18n.t("js.category.create_with_type", typeName: "events"))
      expect(form.field("name").value).to eq("Events")
      expect(category_page).to have_style_icon("calendar-days")
    end

    it "saves calendar view and weekend preferences and the upcoming-events sidebar setting" do
      visit("/c/#{category.slug}/edit/events")

      form.field("category_type_settings.events_calendar_default_view").select("week")
      form.field("category_type_settings.events_calendar_display_weekends").toggle

      banner.click_save
      expect(toast).to have_success(I18n.t("js.saved"))

      expect(SiteSetting.calendar_categories).to include(
        "categoryId=#{category.id};weekends=false;defaultView=week",
      )

      toast.close_button.click
      expect(toast).to have_no_message
      form.field("category_type_site_settings.sidebar_show_upcoming_events").toggle

      banner.click_save
      expect(toast).to have_success(I18n.t("js.saved"))

      expect(SiteSetting.sidebar_show_upcoming_events).to eq(false)
    end

    it "saves and reloads central calendar mode" do
      visit("/c/#{category.slug}/edit/events")

      field_name = "category_type_settings.events_calendar_centralized"

      expect(form.field(field_name).value).to eq(false)

      form.field(field_name).toggle
      banner.click_save

      expect(toast).to have_success(I18n.t("js.saved"))
      expect(SiteSetting.calendar_categories).to include("centralCalendar=true")

      visit("/c/#{category.slug}/edit/events")

      expect(form.field(field_name).value).to eq(true)

      form.field(field_name).toggle
      banner.click_save

      expect(toast).to have_success(I18n.t("js.saved"))
      expect(SiteSetting.calendar_categories).not_to include("centralCalendar")

      visit("/c/#{category.slug}/edit/events")

      expect(form.field(field_name).value).to eq(false)
    end

    it "preloads stored category_settings values onto the edit form" do
      DiscourseEvents::Categories::Types::Events.configure_category(
        category,
        guardian: admin.guardian,
        configuration_values: {
          events_calendar_default_view: "year",
          events_calendar_display_weekends: false,
        },
      )

      visit("/c/#{category.slug}/edit/events")

      expect(form.field("category_type_settings.events_calendar_default_view").value).to eq("year")
      expect(form.field("category_type_settings.events_calendar_display_weekends").value).to eq(
        false,
      )
    end
  end
end
