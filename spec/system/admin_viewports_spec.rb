# frozen_string_literal: true

# Representative admin pages with everything on at desktop, phone and tablet sizes.
# Mobile admin flows have their own specs (sidebar.mobile.header-dropdown, logo.mobile.*,
# user-fields.mobile.row-controls).
RSpec.describe "Admin viewports with everything on" do
  include_context "with everything on"

  fab!(:admin)

  # Path => element that shows the page has rendered.
  let(:pages) do
    pages = {
      "/admin" => "[data-section-id='traffic']",
      "/admin/users/list/active" => ".admin-users-list .users-list",
      "/admin/site_settings/category/all_results" =>
        ".row.setting[data-setting='google_oauth2_prompt']",
      "/admin/config/customize/themes" => ".themes-cards-container",
    }
    if Discourse.plugins_by_name["discourse-ai"]
      pages["/admin/plugins/discourse-ai/ai-models"] = ".admin-plugin-config-page__main-area"
    end
    pages
  end

  before { sign_in(admin) }

  # The dashboard's placeholders and its chart are too wide for an instant while it loads,
  # and each section only loads once it is scrolled into view.
  def wait_for_dashboard
    wait_for_browser_condition(<<~JS)
      (() => {
        const placeholder = document.querySelector(".db-skeleton");
        placeholder?.scrollIntoView();
        return !placeholder && [...document.querySelectorAll(".chart-canvas")].every(
          (canvas) => canvas.clientWidth <= canvas.parentElement.clientWidth
        );
      })()
    JS
  end

  # The unbroken URL in google_oauth2_prompt's description widens all site settings below
  # desktop width.
  let(:too_wide) { %w[/admin/site_settings/category/all_results] }

  def expect_pages_to_fit(width, height, except: [])
    resize_window(width:, height:) do
      pages.each do |path, selector|
        visit(path)
        expect(page).to have_css(selector)
        wait_for_dashboard
        try_until_success do
          extra_width =
            page.evaluate_script(
              "document.documentElement.scrollWidth - document.documentElement.clientWidth",
            )
          expect(extra_width.positive?).to eq(except.include?(path)),
          "#{path} is #{extra_width}px too wide at #{width}px"
        end
      end
    end
  end

  # parity: everything-on.viewport.dashboard.desktop
  # parity: everything-on.viewport.users.desktop
  # parity: everything-on.viewport.site-settings.desktop
  # parity: everything-on.viewport.themes.desktop
  # parity: everything-on.viewport.plugin-page.desktop
  it "renders representative pages at desktop size (1280x832)" do
    expect_pages_to_fit(1280, 832)
  end

  # parity: everything-on.viewport.dashboard.phone
  # parity: everything-on.viewport.users.phone
  # parity: everything-on.viewport.site-settings.phone
  # parity: everything-on.viewport.themes.phone
  # parity: everything-on.viewport.plugin-page.phone
  it "renders representative pages at phone size (390x844)" do
    expect_pages_to_fit(390, 844, except: too_wide)
  end

  # parity: everything-on.viewport.dashboard.tablet
  # parity: everything-on.viewport.users.tablet
  # parity: everything-on.viewport.site-settings.tablet
  # parity: everything-on.viewport.themes.tablet
  # parity: everything-on.viewport.plugin-page.tablet
  it "renders representative pages at tablet size (744x1133)" do
    expect_pages_to_fit(744, 1133, except: too_wide)
  end

  context "as a moderator" do
    fab!(:moderator)

    let(:pages) do
      {
        "/admin" => "[data-section-id='traffic']",
        "/admin/users/list/active" => ".admin-users-list .users-list",
        "/admin/reports" => ".admin-reports-list",
      }
    end

    before { sign_in(moderator) }

    # parity: everything-on.viewport.moderator
    it "renders the staff pages at all three sizes, with the reports' filters too wide on phones" do
      expect_pages_to_fit(1280, 832)
      # A new select control is 325px wide here, which pushes the reset button off the screen.
      expect_pages_to_fit(390, 844, except: %w[/admin/reports])
      expect_pages_to_fit(744, 1133)
    end
  end
end
