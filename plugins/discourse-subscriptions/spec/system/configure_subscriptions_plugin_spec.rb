# frozen_string_literal: true

describe "Configure subscriptions plugin", allow_network: ["js.stripe.com"] do
  fab!(:admin)

  let(:config_page) { PageObjects::Pages::AdminSubscriptionsConfig.new }
  let(:sidebar) { PageObjects::Components::NavigationMenu::Sidebar.new }

  before do
    SiteSetting.discourse_subscriptions_enabled = true
    SiteSetting.navigation_menu = "sidebar"
    sign_in(admin)
  end

  # parity: plugin-subscriptions.config.takes-products-tab-alongside-other
  it "takes the admin to the products tab, alongside the other tabs, once Stripe keys are set" do
    SiteSetting.discourse_subscriptions_secret_key = "sk_test_51xuu"
    SiteSetting.discourse_subscriptions_public_key = "pk_test_51xuu"
    ::Stripe::Product.stubs(:list).returns({ data: [] })

    config_page.visit

    expect(page).to have_current_path("/admin/plugins/discourse-subscriptions/products")
    expect(config_page).to have_tabs("Settings", "Products", "Coupons", "Subscriptions")
  end

  # parity: plugin-subscriptions.config.takes-settings-tab-only-secret
  it "takes the admin to the settings tab when only the secret key is set" do
    SiteSetting.discourse_subscriptions_secret_key = "sk_test_51xuu"

    config_page.visit

    expect(page).to have_current_path("/admin/plugins/discourse-subscriptions/settings")
  end

  # parity: plugin-subscriptions.config.opens-settings-default-without-stripe
  it "opens Settings by default without Stripe keys and explains the empty Products tab" do
    config_page.visit
    expect(page).to have_current_path("/admin/plugins/discourse-subscriptions/settings")
    expect(config_page).to have_tabs("Settings", "Products", "Coupons", "Subscriptions")

    config_page.click_tab("Products")

    expect(page).to have_current_path("/admin/plugins/discourse-subscriptions/products")
    expect(config_page).to have_stripe_unconfigured_notice
  end

  # parity: plugin-subscriptions.config.opens-settings-default-only-publishable
  it "opens Settings by default with only a publishable key and explains the empty Products tab" do
    SiteSetting.discourse_subscriptions_public_key = "pk_test_51xuu"

    config_page.visit
    expect(page).to have_current_path("/admin/plugins/discourse-subscriptions/settings")

    config_page.click_tab("Products")

    expect(page).to have_current_path("/admin/plugins/discourse-subscriptions/products")
    expect(config_page).to have_stripe_unconfigured_notice
  end

  # parity: plugin-subscriptions.config.takes-settings-tab-arriving-another
  it "takes the admin to the settings tab when arriving from another plugin's page" do
    visit("/admin/plugins/poll/settings")

    sidebar.click_section_header("admin-plugins")
    sidebar.click_link_in_section("admin-plugins", "admin_plugin_discourse-subscriptions")

    expect(page).to have_current_path("/admin/plugins/discourse-subscriptions/settings")
  end
end
