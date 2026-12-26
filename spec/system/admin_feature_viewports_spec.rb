# frozen_string_literal: true

# Representative feature pages with everything on, at desktop, phone and tablet
# sizes: none may be wider than the window.
RSpec.describe "Admin feature pages at three viewports" do
  include_context "with everything on"

  fab!(:admin)
  fab!(:moderator)

  before do
    %w[
      rails_env
      content_security_policy_disabled
      email_polling_errored_recently
    ].each { |identifier| Fabricate(:problem_check_tracker, identifier:, last_run_at: 1.hour.ago) }
    Fabricate(
      :problem_check_tracker,
      identifier: "upcoming_change_stable_opted_out",
      target: "enable_new_default_for_hide_suspension_reasons_and_hide_silencing_reasons",
      last_run_at: 1.hour.ago,
    )
    if defined?(Chat)
      Fabricate(
        :incoming_chat_webhook,
        name: "A webhook with a long name that posts deploy notices",
        chat_channel: Fabricate(:chat_channel, name: "deployments-and-releases"),
      )
    end
  end

  # Path => element that shows the page has rendered.
  let(:pages) do
    {
      "/admin" => ".admin-home",
      "/admin/features/users/all-users" => ".admin-feature-users__lists",
      "/admin/features/flags-and-moderation/settings" => ".admin-settings-form .form-kit__field",
      "/admin/features/google-login/settings" => ".admin-settings-form .form-kit__field",
      "/admin/features/themes/themes" => ".admin-feature-item",
      "/admin/features/reports/reports/signups" => ".admin-report",
      "/admin/features/logo/logo" => ".admin-logo-form",
      "/admin/features/uploads-and-previews/files" => ".file-size-picker",
      "/admin/features/mcp-server/access" => ".admin-mcp__access-row",
      "/admin/features/problem-checks/checks" => ".admin-problem-checks__items tbody tr",
      "/admin/all-settings" => ".admin-all-settings__group",
      "/admin/features/about-your-site/community" =>
        ".admin-settings-form__card[data-group='about']",
      "/admin/features/about-your-site/organization" =>
        ".admin-settings-form__card[data-group='contact']",
      "/admin/features/about-your-site/site-admin" => ".admin-settings-form .form-kit__field",
      "/admin/features/about-your-site/advanced" => ".row.setting",
      "/admin/features/localization/languages" => ".admin-settings-form .form-kit__field",
    }.tap do |pages|
      # Core CI runs without plugins.
      if defined?(DiscourseAi)
        pages["/admin/plugins/discourse-ai/ai-llms"] = ".admin-feature-item"
        pages["/admin/plugins/discourse-ai/ai-usage"] = ".ai-usage"
      end
      pages["/admin/plugins/chat/hooks"] = ".admin-chat-incoming-webhooks-edit" if defined?(Chat)
    end
  end

  # The dashboard's sections load once in view, each with a wait of its own for
  # slow machines, and its charts are too wide for an instant.
  def load_dashboard_sections
    count = 'document.querySelectorAll(".db-skeleton").length'
    while (waiting = page.evaluate_script(count)) > 0
      wait_for_browser_condition(<<~JS)
        (() => {
          const placeholders = document.querySelectorAll(".db-skeleton");
          placeholders[0]?.scrollIntoView();
          return placeholders.length < #{waiting};
        })()
      JS
    end
    wait_for_browser_condition(<<~JS)
      [...document.querySelectorAll(".chart-canvas")].every(
        (canvas) => canvas.clientWidth <= canvas.parentElement.clientWidth
      )
    JS
  end

  # Yields on each page, so a check can share its load.
  def overflowing_pages(width, height, user: admin, paths: pages)
    sign_in(user)
    resize_window(width:, height:) do
      paths.filter_map do |path, selector|
        visit(path)
        expect(page).to have_css(selector)
        load_dashboard_sections
        yield path if block_given?
        widest = page.evaluate_script(<<~JS)
          (() => {
            const limit = document.documentElement.clientWidth;
            if (document.documentElement.scrollWidth <= limit) return null;
            const leaves = [...document.querySelectorAll("body *")].filter(
              (el) => !el.children.length && el.getBoundingClientRect().right > limit
            );
            const el = leaves[0];
            return el ? `${el.tagName.toLowerCase()}.${[...el.classList].join(".")}` : "?";
          })()
        JS
        "#{path} (#{widest})" if widest
      end
    end
  end

  it "fits the window at desktop size (1280x832), with at most one primary button on each page" do
    two_primaries = []
    overflowing =
      overflowing_pages(1280, 832) do |path|
        two_primaries << path if page.all("#main-outlet .btn-primary", wait: 0).size > 1
      end

    expect(overflowing).to eq([])
    expect(two_primaries).to be_empty
  end

  it "fits the window at phone size (390x844)" do
    expect(overflowing_pages(390, 844)).to eq([])
  end

  it "fits the window at tablet size (744x1133)" do
    expect(overflowing_pages(744, 1133)).to eq([])
  end

  it "fits the dashboard in the window at all three sizes" do
    dashboard = { "/admin/features/dashboard/highlights" => "[data-section-id='traffic']" }

    [[1280, 832], [390, 844], [744, 1133]].each do |width, height|
      expect(overflowing_pages(width, height, paths: dashboard)).to eq([])
    end
  end

  it "fits the window for moderators at all three sizes" do
    moderator_pages = {
      "/admin" => ".admin-home",
      "/admin/features/users/all-users" => ".admin-feature-users__lists",
      "/admin/features/reports/reports" => ".admin-feature-item",
      "/admin/features/problem-checks/overview" => ".admin-feature-item",
    }

    [[1280, 832], [390, 844], [744, 1133]].each do |width, height|
      expect(overflowing_pages(width, height, user: moderator, paths: moderator_pages)).to eq([])
    end
  end

  it "keeps a long translated title beside its card's badge, and shortens Home's search" do
    translate = ->(key, value) do
      TranslationOverride.upsert!(:en, "admin_js.admin.new_navigation.#{key}", value)
    end
    translate.call("registry.items.reports.name", "Telecommunicationsinfrastructuremaintenance")
    translate.call("home.search", "Search the admin or run an action " * 3)
    sign_in(admin)

    resize_window(width: 390, height: 844) do
      {
        "/admin/features/analytics" => %w[.admin-feature-card__title Telecommunications],
        "/admin" => [".admin-home__search", "Search the admin"],
      }.each do |path, (selector, text)|
        visit(path)
        expect(page).to have_css(selector, text:)

        content, window =
          page.evaluate_script(
            "[document.documentElement.scrollWidth, document.documentElement.clientWidth]",
          )
        expect(content).to eq(window)
      end
    end
  end

  it "fits long names and URLs at all three sizes" do
    word = "Telecommunicationsinfrastructuremaintenance"
    category = Fabricate(:category, name: "A category for everything that fits nowhere else")
    Fabricate(:embeddable_host, host: "discuss.example.com", category:)
    Fabricate(:tag_group, name: "Tags for everything that fits in no other group of tags")
    Fabricate(:user_field, name: word * 2)
    Fabricate(:badge, name: "The badge for people who answer the most questions every single week")
    SiteSetting.set_and_log(:site_description, "https://example.com/#{word * 3}", admin)
    lists = {
      "/admin" => "[data-group='explore']",
      "/admin/features/categories/categories" => ".admin-list__row",
      "/admin/features/tags/tags" => ".admin-feature-tag-groups__group",
      "/admin/features/user-fields/user-fields" => ".d-table__row",
      "/admin/features/badges/badges" => ".admin-badge-groupings__badge",
      "/admin/recent-changes" => ".admin-recent-changes__values",
      "/admin/features/embed-on-your-site/hosts" => ".d-table__row",
    }

    [[1280, 832], [390, 844], [744, 1133]].each do |width, height|
      expect(overflowing_pages(width, height, paths: lists)).to eq([])
    end
  end
end
