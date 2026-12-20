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
      "/admin/features/members/users/all-users" => ".admin-feature-users__lists",
      "/admin/features/moderation/flags-and-moderation/settings" =>
        ".admin-settings-form .form-kit__field",
      "/admin/features/login-and-authentication/social-login/google" =>
        ".admin-settings-form .form-kit__field",
      "/admin/features/appearance/themes-and-components/themes" => ".admin-feature-item",
      "/admin/features/analytics/reports/reports/signups" => ".admin-report",
      "/admin/features/appearance/branding/logo" => ".admin-logo-form",
      "/admin/features/analytics/dashboard/highlights" => ".db-section__row-block-title",
      "/admin/features/community/uploads-and-previews/files" => ".file-size-picker",
      "/admin/features/developers/mcp-server/access" => ".admin-mcp__access-row",
      "/admin/features/advanced/problem-checks/checks" => ".admin-problem-checks__items tbody tr",
      "/admin/all-settings" => ".admin-all-settings__group",
      "/admin/features/site/about-your-site/community" =>
        ".admin-settings-form__card[data-group='about']",
      "/admin/features/site/about-your-site/organization" =>
        ".admin-settings-form__card[data-group='contact']",
      "/admin/features/site/about-your-site/site-admin" => ".admin-settings-form .form-kit__field",
      "/admin/features/site/about-your-site/advanced" => ".row.setting",
      "/admin/features/site/localization/languages" => ".admin-settings-form .form-kit__field",
    }.tap do |pages|
      # Core CI runs without plugins.
      if defined?(DiscourseAi)
        pages["/admin/plugins/discourse-ai/ai-llms"] = ".admin-feature-item"
        pages["/admin/plugins/discourse-ai/ai-usage"] = ".ai-usage"
      end
      pages["/admin/plugins/chat/hooks"] = ".admin-chat-incoming-webhooks-edit" if defined?(Chat)
    end
  end

  def overflowing_pages(width, height, user: admin, paths: pages)
    sign_in(user)
    resize_window(width:, height:) do
      paths.filter_map do |path, selector|
        visit(path)
        expect(page).to have_css(selector)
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

  it "fits the window at desktop size (1280x832)" do
    expect(overflowing_pages(1280, 832)).to eq([])
  end

  it "fits the window at phone size (390x844)" do
    expect(overflowing_pages(390, 844)).to eq([])
  end

  it "fits the window at tablet size (744x1133)" do
    expect(overflowing_pages(744, 1133)).to eq([])
  end

  it "fits the window for moderators at all three sizes" do
    moderator_pages = {
      "/admin" => ".admin-home",
      "/admin/features/members/users/all-users" => ".admin-feature-users__lists",
      "/admin/features/analytics/reports/reports" => ".admin-feature-item",
      "/admin/features/advanced/problem-checks/overview" => ".admin-feature-item",
    }

    [[1280, 832], [390, 844], [744, 1133]].each do |width, height|
      expect(overflowing_pages(width, height, user: moderator, paths: moderator_pages)).to eq([])
    end
  end

  it "has at most one primary button on each page" do
    sign_in(admin)

    two_primaries =
      pages.filter_map do |path, selector|
        visit(path)
        expect(page).to have_css(selector)
        path if page.all("#main-outlet .btn-primary", wait: 0).size > 1
      end

    expect(two_primaries).to be_empty
  end
end
