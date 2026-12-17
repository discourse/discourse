# frozen_string_literal: true

describe "Admin new navigation" do
  fab!(:admin)
  let(:settings_page) { PageObjects::Pages::AdminSiteSettings.new }

  def section_link(id) = ".sidebar-section-link[data-link-name='admin_ia_section_#{id}']"

  before do
    SiteSetting.admin_new_navigation = true
    sign_in(admin)
  end

  it "finds a feature from the sidebar and changes one of its settings" do
    visit "/admin"
    find(section_link("your-site")).click
    find(".admin-feature-card[data-feature-id='about-your-site'] .admin-feature-card__link").click

    expect(page).to have_current_path("/admin/features/your-site/about-your-site")
    expect(page).to have_no_css(".admin-feature-item__tab")

    settings_page.submit_setting_with_keyboard("tos_url", "https://example.com/tos")

    expect(page).to have_css("#{section_link("your-site")}.active")
    try_until_success { expect(SiteSetting.tos_url).to eq("https://example.com/tos") }
  end

  it "lands an old tab URL on the feature page, at the section the tab became" do
    visit "/admin/features/your-site/about-your-site/legal"

    expect(page).to have_current_path(
      %r{/admin/features/your-site/about-your-site#legal\z},
      url: true,
    )
    expect(page).to have_css(".admin-feature-section#legal [data-setting='tos_url']")
    expect(page).to have_css(
      ".admin-feature-section#general .admin-config-area-about__general-settings-section",
    )
    expect(page).to have_css(".admin-feature-toc__link", count: 3)
    expect(page).to have_no_css(".admin-feature-item__tab")
    expect(page).to have_css("#{section_link("your-site")}.active")
  end

  it "opens a favorite saved for an old tab URL at its section" do
    AdminFavoritePage.create!(
      user: admin,
      url: "/admin/features/organize-and-publish/tracking-and-seo/crawlers",
      title: "Tracking & SEO › Crawlers",
      position: 1,
    )
    visit "/admin"

    find("[data-section-name='admin-favorites'] li[data-sidebar-custom-link] a").click

    expect(page).to have_current_path(
      %r{/admin/features/organize-and-publish/tracking-and-seo#crawlers\z},
      url: true,
    )
    expect(page).to have_css(".admin-feature-section#crawlers .row.setting")
    expect(page).to have_css(".admin-feature-section#robots-txt .robots-txt-input")
  end

  it "shows every setting of a feature on its page, and only the changed ones when asked" do
    SiteSetting.blocked_crawler_user_agents = "badbot"
    visit "/admin/features/organize-and-publish/tracking-and-seo"

    expect(page).to have_css(".admin-feature-section", count: 4)
    expect(page).to have_css(".admin-feature-filter__summary", text: "1 changed")

    find(".admin-feature-filter__changed input").click

    expect(page).to have_css(".admin-feature-section .row.setting", count: 1)
    expect(page).to have_css(".row.setting[data-setting='blocked_crawler_user_agents']")
  end

  it "has Permalinks as its own feature: the list, then its settings" do
    Fabricate(:permalink, external_url: "https://example.com")
    visit "/admin/features/organize-and-publish"
    find(".admin-feature-card[data-feature-id='permalinks'] .admin-feature-card__link").click

    expect(page).to have_current_path("/admin/features/organize-and-publish/permalinks/permalinks")
    expect(page).to have_css(".admin-feature-item__tab[data-tab-id='permalinks']", text: "(1)")
    expect(page).to have_css(".admin-feature-tab__page-embed .admin-permalink-item")

    find(".admin-feature-item__tab[data-tab-id='settings'] a").click

    expect(page).to have_css(".row.setting[data-setting='permalink_normalizations']")
  end

  it "flips a feature with the same switch on its card and its page" do
    visit "/admin/features/recognition/badges"
    page_toggle =
      PageObjects::Components::DToggleSwitch.new(".admin-feature-status .d-toggle-switch__checkbox")
    expect(page_toggle).to be_checked
    expect(page).to have_no_css(".row.setting[data-setting='enable_badges']")

    page_toggle.toggle
    PageObjects::Components::Dialog.new.click_danger
    expect(page_toggle).to be_unchecked
    try_until_success { expect(SiteSetting.enable_badges).to eq(false) }

    visit "/admin/features"
    card_toggle =
      PageObjects::Components::DToggleSwitch.new(
        ".admin-feature-card[data-feature-id='badges'] .d-toggle-switch__checkbox",
      )
    expect(card_toggle).to be_unchecked
  end

  it "embeds today's page in the feature's tab" do
    visit "/admin/features/appearance"
    find(
      ".admin-feature-card[data-feature-id='themes-and-components'] .admin-feature-card__link",
    ).click

    expect(page).to have_current_path("/admin/features/appearance/themes-and-components/themes")
    expect(page).to have_css(".admin-feature-tab__page-embed .themes-cards-container")
  end

  it "opens a user from the Users tab, with the feature in the breadcrumbs, and back" do
    user = Fabricate(:user)
    users_tab = "/admin/features/people/users/all-users"

    visit "#{users_tab}?list=new"
    find(".directory-table__row[data-user-id='#{user.id}'] .admin-users-list__username").click

    expect(page).to have_current_path("/admin/users/#{user.id}/#{user.username}")
    expect(page).to have_css(".display-row.username")
    expect(page).to have_css("#{section_link("people")}.active")
    expect(page).to have_css(".d-breadcrumbs__item a[href='/admin/features/people']")

    page.go_back
    expect(page).to have_current_path("#{users_tab}?list=new")
  end

  it "opens today's page for tabs it doesn't embed, keeping its section active" do
    visit "/admin/features/member-experience/localization"
    find(".admin-feature-item__tab[data-tab-id='site-texts'] a").click

    expect(page).to have_current_path(%r{\A/admin/customize/site_texts})
    expect(page).to have_css("#{section_link("member-experience")}.active")
    expect(page).to have_css(
      ".d-breadcrumbs__item a[href='/admin/features/member-experience/localization']",
    )
  end

  it "switches a feature off from its card, once confirmed" do
    visit "/admin/features"
    toggle =
      PageObjects::Components::DToggleSwitch.new(
        ".admin-feature-card[data-feature-id='badges'] .d-toggle-switch__checkbox",
      )
    toggle.toggle
    PageObjects::Components::Dialog.new.click_danger

    expect(toggle).to be_unchecked

    try_until_success { expect(SiteSetting.enable_badges).to eq(false) }
  end

  it "reverts a setting from Recent changes" do
    StaffActionLogger.new(admin).log_site_setting_change("title", "Old title", "New title")
    SiteSetting.title = "New title"

    visit "/admin/recent-changes"
    find("tr", text: "New title").find(".admin-recent-changes__revert").click

    try_until_success { expect(SiteSetting.title).to eq("Old title") }
  end

  it "keeps history and favorites per admin, shown on Home" do
    visit "/admin/features/appearance/branding/color-palettes"
    find(".admin-feature-favorite").click
    visit "/admin"

    expect(page).to have_css(".admin-home__group", text: "Branding › Color palettes")
    expect(page).to have_css(".sidebar-section[data-section-name='admin-favorites']")
  end

  it "reorders Favorites by dragging them in the sidebar" do
    AdminFavoritePage.create!(user: admin, url: "/admin/backups", title: "Backups", position: 1)
    AdminFavoritePage.create!(user: admin, url: "/admin/badges", title: "Badges", position: 2)
    visit "/admin"

    rows = "[data-section-name='admin-favorites'] li[data-sidebar-custom-link]"
    drag_and_drop(
      source: "#{rows}:first-child",
      target: "#{rows}:last-child",
      target_position: {
        x: 30,
        y: 26,
      },
    )

    expect(page).to have_css("#{rows}:first-child", text: "Badges")
    try_until_success do
      expect(AdminFavoritePage.where(user: admin).order(:position).pluck(:title)).to eq(
        %w[Badges Backups],
      )
    end
  end

  it "lists every setting by its new home in All settings" do
    visit "/admin/all-settings"

    expect(page).to have_css(".admin-all-settings [data-setting='logo']")
    expect(page).to have_css(".admin-all-settings", text: "Appearance › Branding › Logo")
  end

  it "reviews flagged posts without leaving the admin" do
    Fabricate(:reviewable_flagged_post)
    visit "/admin"
    find(".sidebar-section-link[data-link-name='admin_review']").click

    expect(page).to have_current_path("/admin/features/moderation/review/queue")
    expect(page).to have_css(".admin-feature-tab__page-embed .review-item")
  end

  context "as a moderator" do
    fab!(:moderator)

    before { sign_in(moderator) }

    it "finds the pages they can use through the trimmed navigation" do
      visit "/admin"
      find(".sidebar-section-link[data-link-name='admin_ia_users']").click

      expect(page).to have_current_path("/admin/features/people/users/all-users")
      expect(page).to have_css(".admin-feature-tab__page-embed .users-list.active")
      expect(page).to have_no_css(section_link("appearance"))
    end
  end
end
