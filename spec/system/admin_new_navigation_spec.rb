# frozen_string_literal: true

describe "Admin new navigation" do
  fab!(:admin)

  def section_link(id) = ".sidebar-section-link[data-link-name='admin_ia_section_#{id}']"
  def feature_link(id) = ".sidebar-section-link[data-link-name='admin_ia_feature_#{id}']"
  def card_link(id) = ".admin-feature-card[data-feature-id='#{id}'] .admin-feature-card__link"

  before { sign_in(admin) }

  it "finds a feature through Site and changes one of its settings" do
    visit "/admin"
    find(section_link("site")).click
    find(card_link("about-your-site")).click
    find(".admin-feature-item__tab[data-tab-id='legal'] a").click

    find(".admin-settings-form input[name='tos_url']").fill_in(with: "https://example.com/tos")
    find(".d-floating-control-bar .btn-primary").click

    expect(page).to have_no_css(".d-floating-control-bar")
    expect(page).to have_current_path("/admin/features/about-your-site/legal")
    expect(page).to have_css("#{section_link("site")}.active")
    expect(SiteSetting.tos_url).to eq("https://example.com/tos")
  end

  it "saves About your site › Organization from the changes banner" do
    visit "/admin/features/about-your-site/organization"
    find(".admin-settings-form input[name='community_owner']").fill_in(with: "ACME staff")
    find(".d-floating-control-bar .btn-primary").click

    expect(page).to have_no_css(".d-floating-control-bar")
    expect(SiteSetting.community_owner).to eq("ACME staff")
  end

  it "lists About your site's other settings on its Advanced tab, and all of them in All settings" do
    visit "/admin/features/about-your-site/community"
    expect(page).to have_css(".admin-settings-form__card[data-group='about']")
    expect(page).to have_css(".admin-settings-form__card[data-group='team']")
    expect(page).to have_no_css(".admin-settings-form__card[data-group='contact']")

    find(".admin-feature-item__tab[data-tab-id='advanced'] a").click
    expect(page).to have_css(".row.setting[data-setting='svg_icon_subset']")
    expect(page).to have_no_css("[data-setting='global_notice']")

    visit "/admin/all-settings?tab=about-your-site"

    expect(page).to have_css(".admin-all-settings__tab", text: "About your site")
    expect(page).to have_css(
      "[data-group='about-your-site'] [data-subheading='advanced'] ~ [data-setting='svg_icon_subset']",
    )
    expect(page).to have_css("[data-setting='tos_url']")
    expect(page).to have_css("#{section_link("site")}.active")

    find(".admin-all-settings__back").click
    expect(page).to have_current_path("/admin/features/about-your-site/community")
  end

  it "opens Problem checks on its list, with its state on Overview" do
    Fabricate(:admin_notice, identifier: "host_names", priority: "high")

    visit "/admin/features/advanced"
    find(card_link("problem-checks")).click

    expect(page).to have_css(".admin-feature-item__tab[data-tab-id='problems'] a.active")
    find(".admin-feature-item__tab[data-tab-id='overview'] a").click
    expect(page).to have_css(".admin-feature-overview__status .d-pill.--danger")
    find(".admin-feature-overview__numbers a.d-stat-tile__value", match: :first).click
    expect(page).to have_current_path("/admin/features/problem-checks/problems")
  end

  it "embeds today's page in the feature's tab" do
    visit "/admin/features/appearance"
    find(card_link("themes")).click

    expect(page).to have_current_path("/admin/features/themes/themes")
    expect(page).to have_css(".admin-feature-tab__page-embed .themes-cards-container")
  end

  it "opens a user from the Users tab, with the feature in the breadcrumbs, and back" do
    user = Fabricate(:user)
    users_tab = "/admin/features/users/all-users"

    visit "#{users_tab}?list=new"
    find(".directory-table__row[data-user-id='#{user.id}'] .admin-users-list__username").click

    expect(page).to have_current_path("/admin/features/users/all-users/#{user.id}/#{user.username}")
    expect(page).to have_css(".display-row.username")
    expect(page).to have_css("#{section_link("members")}.active")
    expect(page).to have_css(".d-breadcrumbs__item a[href='/admin/features/members']")

    page.go_back
    expect(page).to have_current_path("#{users_tab}?list=new")
  end

  it "searches site texts in their tab and edits one under the feature's breadcrumbs" do
    site_texts = PageObjects::Pages::AdminSiteTexts.new
    visit "/admin/features/localization/site-texts"
    site_texts.search("js.skip_to_main_content")

    expect(site_texts).to have_translation_key("js.skip_to_main_content")
    expect(page).to have_current_path(/q=js.skip_to_main_content/)

    first(".site-text-edit").click

    expect(page).to have_css(".edit-site-text__key")
    expect(page).to have_current_path(%r{\A/admin/features/localization/site-texts/.+})
    expect(page).to have_css("#{section_link("site")}.active")
    expect(page).to have_css(".d-breadcrumbs__item a[href='/admin/features/localization']")
  end

  it "regroups, edits and creates badges on the Badges tab" do
    badge = Badge.find(Badge::Autobiographer)
    visit "/admin/features/badges/badges"

    find(".admin-badge-groupings__add").click
    find(".admin-badge-groupings__name-input").fill_in(with: "Events")
    find(
      ".admin-badge-groupings__badge[data-reorderable-key='#{badge.id}'] .d-reorderable-list__handle",
    ).click
    find(".d-reorderable-list__move-item.--list", text: "Events").click
    find(".admin-badge-groupings__save").click

    expect(page).to have_css(".admin-badge-groupings__save[disabled]")
    expect(badge.reload.badge_grouping).to eq(BadgeGrouping.find_by(name: "Events"))

    find(".admin-badge-groupings__badge-toggle [data-badge-name='#{badge.name}']").click
    form = PageObjects::Components::FormKit.new(".admin-badge-groupings__form")
    form.field("allow_title").toggle
    form.submit

    expect(page).to have_no_css(".admin-badge-groupings__form")
    expect(badge.reload.allow_title).to eq(true)

    events = find(".admin-badge-groupings__grouping", text: "Events")
    events.find(".admin-badge-groupings__new-badge").click
    form = PageObjects::Components::FormKit.new(".admin-badge-groupings__draft")
    form.field("name").fill_in("Party starter")
    form.field("icon").select("truck-medical")
    form.submit

    expect(events).to have_css(".badge-display-name", text: "Party starter")
    expect(Badge.find_by(name: "Party starter").badge_grouping.name).to eq("Events")
  end

  it "lists problems on Problem checks and dismisses one" do
    ProblemCheck.stubs(:realtime).returns(stub(run_all: nil))
    Fabricate(:admin_notice, identifier: "host_names", priority: "low")
    Fabricate(:admin_notice, identifier: "starttls_disabled", priority: "high")

    visit "/admin/features/problem-checks/problems"

    expect(page).to have_css(
      "[data-test-site-advice-problem]:first-child",
      text: "STARTTLS disabled",
    )

    find("[data-test-site-advice-problem]", text: "default localhost hostname").find(
      "[data-test-site-advice-ignore]",
    ).click

    expect(page).to have_no_css("[data-test-site-advice-problem]", text: "localhost hostname")
    expect(AdminNotice.problem.count).to eq(1)
  end

  it "replaces a feature in Home's Explore once it's in Recent" do
    visit "/admin"
    expect(page).to have_css("[data-group='explore'] .admin-feature-tile", count: 6)
    picks = all("[data-group='explore'] .admin-feature-tile__title").first(3).map(&:text)

    first("[data-group='explore'] .admin-feature-tile").click
    expect(page).to have_no_css(".admin-home")

    visit "/admin"
    expect(page).to have_css("[data-group='recent'] .admin-feature-tile")
    expect(page).to have_css("[data-group='explore'] .admin-feature-tile", count: 6)
    expect(all("[data-group='explore'] .admin-feature-tile__title").first(2).map(&:text)).to eq(
      picks.drop(1),
    )
  end

  it "says how many problems there are on Home, and opens them" do
    ProblemCheck.stubs(:realtime).returns(stub(run_all: nil))
    Fabricate(:admin_notice, identifier: "host_names", priority: "low")

    visit "/admin"
    find(".admin-home__problems", text: "1 problem").click

    expect(page).to have_current_path("/admin/features/problem-checks/problems")
    expect(page).to have_css("[data-test-site-advice-problem]", text: "localhost hostname")
  end

  it "switches a feature off in its page's header, once confirmed, and says so on its card" do
    visit "/admin/features/badges/badges"
    toggle = PageObjects::Components::DToggleSwitch.new(".d-page-header .d-toggle-switch__checkbox")
    toggle.toggle
    PageObjects::Components::Dialog.new.click_danger

    expect(toggle).to be_unchecked

    try_until_success { expect(SiteSetting.enable_badges).to eq(false) }

    find(".d-breadcrumbs__item a[href='/admin/features/members']").click
    expect(page).to have_css(
      ".admin-feature-card[data-feature-id='badges'] .admin-feature-card__badge.--status",
      text: "Off",
    )
  end

  it "reverts a setting from Recent activity's Recent changes tab, found from Home" do
    StaffActionLogger.new(admin).log_site_setting_change("title", "Old title", "New title")
    SiteSetting.title = "New title"

    visit "/admin/features/logo/logo"
    expect(page).to have_css(".admin-feature-tab")
    visit "/admin"
    find(".admin-home [data-group='recent'] h2 a").click
    expect(page).to have_current_path("/admin/history")
    find(".d-page-header a[href='/admin/recent-changes']").click

    find("tr", text: "New title").find(".admin-recent-changes__revert").click

    try_until_success { expect(SiteSetting.title).to eq("Old title") }
  end

  it "keeps history and favorites per admin" do
    visit "/admin/features/logo/mobile"
    find(".admin-feature-favorite").click
    visit "/admin/history"

    expect(page).to have_css(".admin-history__pages", text: "Logo › Mobile")
    expect(page).to have_css(".sidebar-section[data-section-name='admin-favorites']")
  end

  it "reorders Favorites by dragging them in the sidebar" do
    admin.upsert_custom_fields(
      AdminFavoritePage::SEEDED_CUSTOM_FIELD => AdminFavoritePage::SEEDS.map { _1[:url] }.join(","),
    )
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

    expect(page).to have_css(".admin-all-settings__section-title", text: "Branding")
    expect(page).to have_css(".admin-all-settings__group:last-child[data-group='legacy']")
    expect(page).to have_no_css(".admin-all-settings [data-setting='logo']")

    find("[data-group='logo'] .admin-all-settings__group-toggle").click
    expect(page).to have_css(".admin-all-settings [data-setting='logo']")

    find(".admin-site-settings-filter-controls .d-filter-controls__input").fill_in(
      with: "logo_small",
    )
    expect(page).to have_css(
      "[data-group='logo'] [data-subheading='logo'] ~ [data-setting='logo_small']",
    )
    expect(page).to have_no_css("[data-group='logo'] [data-setting='digest_logo']")
    expect(page).to have_current_path("/admin/all-settings?filter=logo_small")

    visit "/admin/all-settings?filter=logo_small"
    expect(page).to have_field(with: "logo_small")
    expect(page).to have_css("[data-group='logo'] [data-setting='logo_small']")
  end

  it "keeps the open group's title below its section's while its settings scroll" do
    visit "/admin/all-settings"
    toggle = find("[data-group='posting'] .admin-all-settings__group-toggle")
    toggle.click
    expect(page).to have_css("[data-group='posting'] .row.setting")

    group_top = <<~JS
      document.querySelector("[data-group='posting']").getBoundingClientRect().top
    JS
    page.execute_script("window.scrollBy(0, #{group_top.strip} + 1500)")
    wait_for_browser_condition(<<~JS)
      (() => {
        const rect = (element) => element.getBoundingClientRect();
        const group = document.querySelector("[data-group='posting']");
        const section = group.closest(".admin-all-settings__section").querySelector("h2");
        const title = group.querySelector(".admin-all-settings__group-toggle");
        const header = document.querySelector(".d-header");
        return (
          rect(group).top < 0 &&
          Math.abs(rect(section).top - rect(header).bottom) <= 1 &&
          Math.abs(rect(title).top - rect(section).bottom) <= 1
        );
      })()
    JS

    # Closing it from there goes back to where the group starts.
    toggle.click
    expect(page).to have_no_css("[data-group='posting'] .row.setting")
    expect(page.evaluate_script(group_top)).to be > 0
  end

  it "reviews flagged posts without leaving the admin" do
    Fabricate(:reviewable_flagged_post)
    visit "/admin"
    find(
      ".sidebar-section-link[data-link-name='admin_ia_favorite_/admin/features/review/queue']",
    ).click

    expect(page).to have_current_path("/admin/features/review/queue")
    expect(page).to have_css(".admin-feature-tab__page-embed .review-item")
  end

  context "as a moderator" do
    fab!(:moderator)

    before { sign_in(moderator) }

    it "finds the pages they can use through the trimmed navigation" do
      visit "/admin"
      expect(page).to have_css(".admin-home")
      find(".sidebar-section-link[data-link-name='admin_ia_users']").click

      expect(page).to have_current_path("/admin/features/users/all-users")
      expect(page).to have_css(".admin-feature-tab__page-embed .users-list.active")
      expect(page).to have_no_css(section_link("appearance"))
    end

    it "sees what needs attention on Problem checks, without dismissing" do
      ProblemCheck.stubs(:realtime).returns(stub(run_all: nil))
      Fabricate(:admin_notice, identifier: "host_names", priority: "low")

      visit "/admin/features/problem-checks/problems"

      expect(page).to have_css("[data-test-site-advice-problem]", text: "localhost hostname")
      expect(page).to have_no_css("[data-test-site-advice-ignore]")
      expect(page).to have_no_css(".admin-feature-item__tab[data-tab-id='checks']")
    end
  end
end
