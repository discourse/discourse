# frozen_string_literal: true

RSpec.describe "Discourse Workflows - admin page of cards" do
  fab!(:admin)

  before do
    SiteSetting.enable_discourse_workflows = true
    SiteSetting.navigation_menu = "sidebar"
    sign_in(admin)
  end

  let(:favorite) do
    ".sidebar-section-link[data-link-name='admin_ia_favorite_/admin/plugins/discourse-workflows/workflows']"
  end
  let(:community) { "[data-link-name='admin_ia_section_community'][aria-expanded='true']" }
  let(:overview) { ".sidebar-section-link[data-link-name='admin_ia_overview_community']" }

  it "is a Favorite that opens the list, with its card in Community's features" do
    visit("/admin/features/community")
    expect(page).to have_css("#{overview}.active")
    expect(page).to have_css(".admin-feature-card[data-feature-id='workflows']")

    find(favorite, text: "Workflows").click

    expect(page).to have_current_path("/admin/plugins/discourse-workflows/workflows")
    expect(page).to have_css("#{favorite}.active")
    expect(page).to have_css("#{community}:not(.active)")
    expect(page).to have_css(".d-breadcrumbs__item a[href='/admin/features/community']")
    expect(page).to have_css(".admin-feature-favorite.--active")
  end

  it "shows the workflow tools as cards and as the tabs of one page" do
    visit("/admin/features/workflows")

    expect(page).to have_css(".d-page-header__title", text: "Workflows")
    expect(page).to have_css(".admin-feature-page-stats", text: "Last 7 days")
    parts =
      page
        .all(".admin-feature-list__section", count: 3)
        .map do |part|
          [
            part.find(".admin-feature-list__section-title").text,
            part.all(".admin-feature-card").map { _1["data-tab-id"] },
          ]
        end
    expect(parts).to eq(
      [
        ["Build", %w[workflows templates]],
        ["Monitor", %w[executions]],
        ["Configure", %w[variables data-tables credentials advanced]],
      ],
    )
    expect(page).to have_css("#{favorite}.active")

    find(".admin-feature-card[data-tab-id='executions'] .admin-feature-card__link").click

    expect(page).to have_css(".admin-feature-item__tab[data-tab-id='executions'] a.active")
    expect(page.all(".admin-feature-item__tab").map { _1["data-tab-id"] }).to eq(
      %w[workflows variables data-tables credentials templates executions advanced],
    )
    expect(page).to have_css("#{favorite}.active")

    find(".d-breadcrumbs__item a", exact_text: "Workflows").click
    expect(page).to have_current_path("/admin/features/workflows")
  end

  it "opens the tab a feature of its own became" do
    visit("/admin/features/workflow-settings/settings")
    expect(page).to have_current_path("/admin/features/workflows/advanced")
  end

  it "turns on from its page's header while it is off" do
    SiteSetting.enable_discourse_workflows = false
    visit("/admin/features/workflows")

    switch = PageObjects::Components::DToggleSwitch.new(".d-page-header .d-toggle-switch__checkbox")
    expect(switch).to be_unchecked
    expect(page).to have_css("[data-name='discourse_workflows_ai_authoring_enabled']")
    switch.toggle

    expect(switch).to be_checked
    expect(SiteSetting.enable_discourse_workflows).to eq(true)
  end
end
