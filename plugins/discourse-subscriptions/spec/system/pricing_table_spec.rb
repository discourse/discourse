# frozen_string_literal: true

RSpec.describe "Pricing Table", allow_network: ["js.stripe.com"] do
  fab!(:admin)
  fab!(:product) { Fabricate(:product, external_id: "prod_OiK") }
  let(:dialog) { PageObjects::Components::Dialog.new }
  let(:product_subscriptions_page) { PageObjects::Pages::AdminSubscriptionProduct.new }

  before do
    SiteSetting.discourse_subscriptions_enabled = true
    SiteSetting.discourse_subscriptions_extra_nav_subscribe = true

    SiteSetting.discourse_subscriptions_secret_key = "sk_test_51xuu"
    SiteSetting.discourse_subscriptions_public_key = "pk_test_51xuu"

    SiteSetting.discourse_subscriptions_pricing_table_enabled = true

    # this needs to be stubbed or it will try to make a request to stripe
    one_product = {
      id: "prod_OiK",
      active: true,
      name: "Tomtom",
      metadata: {
        description: "Photos of tomtom",
        repurchaseable: true,
      },
    }
    ::Stripe::Product.stubs(:list).returns({ data: [one_product] })
    ::Stripe::Product.stubs(:delete).returns({ id: "prod_OiK" })
    ::Stripe::Product.stubs(:retrieve).returns(one_product)
    ::Stripe::Price.stubs(:list).returns({ data: [] })
  end

  it "links to, redirects to, and renders the pricing table when enabled" do
    sign_in(admin)
    SiteSetting.discourse_subscriptions_campaign_enabled = true
    visit("/")

    link = find(".campaign-banner-info-button")
    uri = URI.parse(link[:href])
    expect(uri.path).to eq("/s/subscriptions")

    expect(page).to have_css("li.nav-item_subscribe a[href='/s/subscriptions']")
    find("li.nav-item_subscribe a").click

    expect(page).to have_selector(
      "div.container",
      text: "There are currently no products available.",
    )

    visit("/s")
    expect(page).to have_current_path("/s/subscriptions")

    SiteSetting.discourse_subscriptions_pricing_table_id = "prctbl_123"
    visit("/s/subscriptions")

    pricing_table = find("stripe-pricing-table", visible: :all)
    client_reference_id = pricing_table["client-reference-id"]

    expect(client_reference_id).to be_present
    expect(
      User.find_signed(
        client_reference_id,
        purpose: DiscourseSubscriptions::CHECKOUT_SESSION_USER_REFERENCE_PURPOSE,
      ),
    ).to eq(admin)
  end

  it "links to and redirects to the legacy subscribe flow when pricing tables are disabled" do
    sign_in(admin)
    SiteSetting.discourse_subscriptions_pricing_table_enabled = false
    SiteSetting.discourse_subscriptions_campaign_enabled = true
    visit("/")

    link = find(".campaign-banner-info-button")
    uri = URI.parse(link[:href])
    expect(uri.path).to eq("/s")

    expect(page).to have_css("li.nav-item_subscribe a[href='/s']")
    find("li.nav-item_subscribe a").click
    expect(page).to have_selector("div.title-wrapper h1", text: "Subscribe")

    visit("/s/subscriptions")
    expect(page).to have_current_path("/s/prod_OiK")
  end

  it "Shows a log in message if not signed in" do
    visit("/")

    find("li.nav-item_subscribe a").click

    expect(page).to have_selector(
      "div.container",
      text: "Log in or create an account to subscribe.",
    )
  end
end
