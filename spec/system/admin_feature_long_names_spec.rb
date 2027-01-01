# frozen_string_literal: true

describe "Admin feature lists with long names" do
  fab!(:admin)

  let(:word) { "Telecommunicationsinfrastructuremaintenance" }
  # Path => element that shows the list has rendered.
  let(:lists) do
    {
      "/admin/features/spaces/discussion/categories" =>
        ".admin-feature-category-list .admin-list__row",
      "/admin/features/spaces/discussion/tags" => ".admin-feature-tag-groups__group",
      "/admin/features/members/user-fields/user-fields" => ".admin-user_field-item",
      "/admin/features/members/badges/badges" => ".admin-badge-list-item",
      "/admin/features/appearance/branding/color-palettes" => ".color-palette__details",
      "/admin/recent-changes" => ".admin-recent-changes__values",
      "/admin/history" => ".admin-history__clear",
      "/admin/features/developers/embed-on-your-site/hosts" => ".d-table__row",
      "/admin/features/community/uploads-and-previews/files" => ".file-size-picker",
      "/admin/features/developers/mcp-server/access" => ".admin-mcp__access-row",
      # Its settings' descriptions have long URLs.
      "/admin/features/login-and-authentication/social-login/google" =>
        ".admin-settings-form .form-kit__container-description",
    }
  end

  before do
    SiteSetting.admin_new_navigation = true
    sign_in(admin)
  end

  def widths
    page.evaluate_script(
      "[document.documentElement.scrollWidth, document.documentElement.clientWidth]",
    )
  end

  it "fits them at desktop, phone and tablet sizes" do
    SiteSetting.tagging_enabled = true
    McpGroupScope.ensure_admins!
    category = Fabricate(:category, name: "A category for everything that fits nowhere else")
    Fabricate(:embeddable_host, host: "discuss.example.com", category:)
    Fabricate(:tag_group, name: "Tags for everything that fits in no other group of tags")
    Fabricate(:user_field, name: word * 2)
    Fabricate(:badge, name: word * 2)
    Fabricate(:color_scheme, name: word * 2)
    SiteSetting.set_and_log(:site_description, "https://example.com/#{word * 3}", admin)

    overflowing =
      [[1280, 832], [390, 844], [744, 1133]].flat_map do |width, height|
        resize_window(width:, height:) do
          lists.filter_map do |path, selector|
            visit(path)
            expect(page).to have_css(selector)
            content, window = widths
            "#{path} at #{width}: #{content}" if content > window
          end
        end
      end

    expect(overflowing).to eq([])
  end

  it "keeps a long translated title beside its card's badge, and shortens Home's search" do
    SiteSetting.enable_command_center = true
    translate = ->(key, value) { TranslationOverride.upsert!(:en, "admin_js.#{key}", value) }
    translate.call("admin.new_navigation.registry.items.groups.name", word)
    translate.call("admin.new_navigation.home.search", "Search the admin or run an action " * 3)

    resize_window(width: 390, height: 844) do
      { "/admin/features/members" => word, "/admin" => "Search the admin" }.each do |path, text|
        visit(path)
        expect(page).to have_css(".admin-feature-card__title, .admin-home__search", text:)

        content, window = widths
        expect(content).to eq(window)
      end
    end
  end

  it "fits Discourse ID's numbers on phones in Arabic" do
    SiteSetting.discourse_id_client_id = "id"
    SiteSetting.discourse_id_client_secret = "secret"
    SiteSetting.enable_discourse_id = true
    SiteSetting.default_locale = "ar"

    resize_window(width: 390, height: 844) do
      visit("/admin/features/login-and-authentication/discourse-id/settings")
      expect(page).to have_css(".discourse-id-stats__item")

      content, window = widths
      expect(content).to eq(window)
    end
  end

  it "keeps short names' words whole on phones" do
    McpGroupScope.ensure_admins!
    names = {
      "/admin/features/members/badges/badges" => "[data-badge-name='Regular'] .badge-display-name",
      "/admin/features/developers/mcp-server/access" =>
        ".admin-mcp__access-row .d-table__overview-name",
    }

    resize_window(width: 390, height: 844) do
      lines =
        names.transform_values do |selector|
          visit(names.key(selector))
          expect(page).to have_css(selector)

          page.evaluate_script(<<~JS)
            (() => {
              const range = document.createRange();
              range.selectNodeContents(document.querySelector("#{selector}"));
              return range.getClientRects().length;
            })()
          JS
        end

      expect(lines.values).to eq([1, 1])
    end
  end

  it "keeps a status in one piece on desktop" do
    ProblemCheckTracker[:rails_env, word * 3].no_problem!

    resize_window(width: 1280, height: 832) do
      visit("/admin/features/advanced/problem-checks/checks")
      expect(page).to have_css(".status-label-text")

      lines = page.evaluate_script(<<~JS)
        (() => {
          const range = document.createRange();
          range.selectNodeContents(document.querySelector(".status-label-text"));
          return new Set([...range.getClientRects()].map((r) => Math.round(r.top))).size;
        })()
      JS

      expect(lines).to eq(1)
    end
  end

  it "keeps the space under an upcoming change's Availability on phones" do
    resize_window(width: 390, height: 844) do
      visit("/admin/features/site/updates/upcoming-changes")
      expect(page).to have_css(".upcoming-change__availability-cell")

      row_gap = page.evaluate_script(<<~JS)
        getComputedStyle(document.querySelector(".upcoming-change__availability-cell")).rowGap
      JS

      expect(row_gap).to eq("8px")
    end
  end

  it "keeps a name clear of the row's buttons on phones" do
    # One-letter words fill each line up to where the buttons are.
    name = (["a"] * 60).join(" ")
    Fabricate(:user_field, name:)

    resize_window(width: 390, height: 844) do
      visit("/admin/features/members/user-fields/user-fields")
      expect(page).to have_css(".admin-user_field-item", text: name)

      overlaps = page.evaluate_script(<<~JS)
        (() => {
          const row = [...document.querySelectorAll(".admin-user_field-item")].find((r) =>
            r.textContent.includes("#{name}")
          );
          const range = document.createRange();
          range.selectNodeContents(row.querySelector(".d-table__overview-name"));
          const lines = [...range.getClientRects()];
          return [...row.querySelectorAll(".--controls .btn")].some((button) => {
            const b = button.getBoundingClientRect();
            return lines.some(
              (l) => l.right > b.left && l.left < b.right && l.bottom > b.top && l.top < b.bottom
            );
          });
        })()
      JS

      expect(overlaps).to eq(false)
    end
  end
end
