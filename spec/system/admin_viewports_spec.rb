# frozen_string_literal: true

# Representative admin pages with everything on at desktop, phone and tablet sizes.
# Mobile admin flows have their own specs (sidebar.mobile.header-dropdown, logo.mobile.*,
# user-fields.mobile.row-controls).
RSpec.describe "Admin viewports with everything on" do
  include_context "with everything on"

  fab!(:admin)

  # Path => element that shows the page has rendered. With the new admin navigation on,
  # /admin is Home and /admin/dashboard opens the Analytics › Dashboard tab (moderators stay
  # on today's page), and the old users list and site settings URLs open the All users tab
  # and All settings (AdminRedirects).
  let(:pages) do
    pages = {
      "/admin/dashboard" => ".db-section.--traffic",
      "/admin/users/list/active" => ".admin-feature-users .users-list",
      "/admin/site_settings/category/all_results" => ".admin-all-settings__group",
      "/admin/config/customize/themes" => ".themes-cards-container",
    }
    if Discourse.plugins_by_name["discourse-ai"]
      pages["/admin/plugins/discourse-ai/ai-models"] = ".admin-plugin-config-page__main-area"
    end
    pages
  end

  before { sign_in(admin) }

  # The dashboard's placeholders and its chart are too wide for an instant while it loads.
  def overflows_horizontally?
    wait_for_browser_condition(<<~JS)
      !document.querySelector(".db-skeleton") &&
        [...document.querySelectorAll(".chart-canvas")].every(
          (canvas) => canvas.clientWidth <= canvas.parentElement.clientWidth
        )
    JS
    page.evaluate_script(
      "document.documentElement.scrollWidth > document.documentElement.clientWidth",
    )
  end

  def results_at(width, height)
    resize_window(width:, height:) do
      pages.to_h do |path, selector|
        visit(path)
        [path, { rendered: page.has_css?(selector), overflows: overflows_horizontally? }]
      end
    end
  end

  # The dashboard's Traffic link arrows stick out 9px at every size.
  def expected(overflowing:)
    pages.keys.index_with { |path| { rendered: true, overflows: overflowing.include?(path) } }
  end

  # parity: everything-on.viewport.dashboard.desktop
  # parity: everything-on.viewport.users.desktop
  # parity: everything-on.viewport.site-settings.desktop
  # parity: everything-on.viewport.themes.desktop
  # parity: everything-on.viewport.plugin-page.desktop
  it "renders representative pages at desktop size (1280x832)" do
    expect(results_at(1280, 832)).to eq(expected(overflowing: %w[/admin/dashboard]))
  end

  # parity: everything-on.viewport.dashboard.phone
  # parity: everything-on.viewport.users.phone
  # parity: everything-on.viewport.site-settings.phone
  # parity: everything-on.viewport.themes.phone
  # parity: everything-on.viewport.plugin-page.phone
  it "renders representative pages at phone size (390x844)" do
    expect(results_at(390, 844)).to eq(expected(overflowing: %w[/admin/dashboard]))
  end

  # parity: everything-on.viewport.dashboard.tablet
  # parity: everything-on.viewport.users.tablet
  # parity: everything-on.viewport.site-settings.tablet
  # parity: everything-on.viewport.themes.tablet
  # parity: everything-on.viewport.plugin-page.tablet
  it "renders representative pages at tablet size (744x1133)" do
    expect(results_at(744, 1133)).to eq(expected(overflowing: %w[/admin/dashboard]))
  end

  context "as a moderator" do
    fab!(:moderator)

    let(:pages) do
      {
        "/admin/dashboard" => ".db-section.--traffic",
        "/admin/users/list/active" => ".admin-users-list .users-list",
        "/admin/reports" => ".admin-reports-list",
      }
    end

    before { sign_in(moderator) }

    # Unlike the admin dashboard, the moderator one does not overflow.
    # parity: everything-on.viewport.moderator
    it "renders the staff pages at all three sizes without overflow" do
      [[1280, 832], [390, 844], [744, 1133]].each do |width, height|
        expect(results_at(width, height)).to eq(expected(overflowing: []))
      end
    end
  end
end
