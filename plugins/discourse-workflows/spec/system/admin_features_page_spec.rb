# frozen_string_literal: true

RSpec.describe "Discourse Workflows - admin page of cards" do
  fab!(:admin)

  before do
    SiteSetting.enable_discourse_workflows = true
    SiteSetting.navigation_menu = "sidebar"
    sign_in(admin)
  end

  it "shows the workflow tools as cards in Build, Monitor and Configure" do
    visit("/admin/features/workflows")

    expect(page).to have_css(".d-page-header__title", exact_text: "Workflows")
    expect(page).to have_css(".admin-feature-page-stats", text: "Last 7 days")
    parts =
      page
        .all(".admin-feature-list__section", count: 3)
        .map do |part|
          [
            part.find(".admin-feature-list__section-title").text,
            part.all(".admin-feature-card").map { _1["data-feature-id"] },
          ]
        end
    expect(parts).to eq(
      [
        ["Build", %w[workflow-list workflow-templates]],
        ["Monitor", %w[workflow-executions]],
        [
          "Configure",
          %w[workflow-variables workflow-credentials workflow-data-tables workflow-settings],
        ],
      ],
    )
    expect(page).to have_css(
      ".sidebar-section-link[data-link-name='admin_ia_section_workflows'].active",
    )

    find(
      ".admin-feature-card[data-feature-id='workflow-executions'] .admin-feature-card__link",
    ).click

    expect(page).to have_current_path(
      %r{\A/admin/(features/workflow-executions|plugins/discourse-workflows/executions)},
    )
    expect(page).to have_css(".d-breadcrumbs__item:nth-child(2)", exact_text: "Workflows")
    expect(page).to have_css(".d-breadcrumbs__item:last-child", exact_text: "Executions")
    expect(page).to have_css(
      ".sidebar-section-link[data-link-name='admin_ia_section_workflows'].active",
    )
  end

  it "opens on the switch to turn Workflows on while it is off" do
    SiteSetting.enable_discourse_workflows = false
    visit("/admin/features/workflows")

    switch = PageObjects::Components::DToggleSwitch.new(".admin-feature-upcoming-change__toggle")
    expect(switch).to be_unchecked
    expect(page).to have_css("[data-name='discourse_workflows_ai_authoring_enabled']")
    switch.toggle

    expect(switch).to be_checked
    expect(SiteSetting.enable_discourse_workflows).to eq(true)
  end
end
