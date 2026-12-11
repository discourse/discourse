# frozen_string_literal: true

describe "Configure subscriptions plugin", allow_network: ["js.stripe.com"] do
  fab!(:admin)

  let(:config_page) { PageObjects::Pages::AdminSubscriptionsConfig.new }
  let(:sidebar) { PageObjects::Components::NavigationMenu::Sidebar.new }
  let(:tab_labels) do
    [
      I18n.t("admin_js.admin.plugins.change_settings_short"),
      I18n.t("js.discourse_subscriptions.admin.products.title"),
      I18n.t("js.discourse_subscriptions.admin.coupons.title"),
      I18n.t("js.discourse_subscriptions.admin.subscriptions.title"),
    ]
  end

  before do
    SiteSetting.discourse_subscriptions_enabled = true
    SiteSetting.navigation_menu = "sidebar"
    sign_in(admin)
  end

  it "takes the admin to the products tab, alongside the other tabs, once Stripe keys are set" do
    SiteSetting.discourse_subscriptions_secret_key = "sk_test_51xuu"
    SiteSetting.discourse_subscriptions_public_key = "pk_test_51xuu"
    ::Stripe::Product.stubs(:list).returns({ data: [] })

    config_page.visit

    expect(page).to have_current_path("/admin/plugins/discourse-subscriptions/products")
    expect(config_page).to have_tabs(*tab_labels)
  end

  it "takes the admin to the settings tab when only the secret key is set" do
    SiteSetting.discourse_subscriptions_secret_key = "sk_test_51xuu"

    config_page.visit

    expect(page).to have_current_path("/admin/plugins/discourse-subscriptions/settings")
  end

  it "opens Settings by default without Stripe keys and explains the empty Products tab" do
    config_page.visit
    expect(page).to have_current_path("/admin/plugins/discourse-subscriptions/settings")
    expect(config_page).to have_tabs(*tab_labels)

    config_page.click_tab(I18n.t("js.discourse_subscriptions.admin.products.title"))

    expect(page).to have_current_path("/admin/plugins/discourse-subscriptions/products")
    expect(config_page).to have_stripe_unconfigured_notice
  end

  it "opens Settings by default with only a publishable key and explains the empty Products tab" do
    SiteSetting.discourse_subscriptions_public_key = "pk_test_51xuu"

    config_page.visit
    expect(page).to have_current_path("/admin/plugins/discourse-subscriptions/settings")

    config_page.click_tab(I18n.t("js.discourse_subscriptions.admin.products.title"))

    expect(page).to have_current_path("/admin/plugins/discourse-subscriptions/products")
    expect(config_page).to have_stripe_unconfigured_notice
  end

  it "takes the admin to the settings tab when arriving from another plugin's page" do
    visit("/admin/plugins/poll/settings")

    sidebar.click_section_header("admin-plugins")
    sidebar.click_link_in_section("admin-plugins", "admin_plugin_discourse-subscriptions")

    expect(page).to have_current_path("/admin/plugins/discourse-subscriptions/settings")
  end
end
