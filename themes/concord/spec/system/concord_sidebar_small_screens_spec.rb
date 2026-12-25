# frozen_string_literal: true

require_relative "../support/concord_sidebar"

RSpec.describe "Concord sidebar" do
  include_context "with the Concord sidebar"

  describe "small screens" do
    # Where the channel's own box sits, to check what a row above it costs it.
    def channel_box
      page.evaluate_script(<<~JS)
        (() => {
          const r = document.querySelector(".chat-channel").getBoundingClientRect();
          return { top: r.top, bottom: r.bottom };
        })()
      JS
    end

    def opens_channel_list_from_header
      visit("/chat/c/hangout/#{chat_channel.id}")

      header = find(".concord-channel-header")
      expect(header).to have_css(".concord-channel-header__name", text: "hangout")
      expect(page).to have_no_css(".d-header .home-logo-wrapper-outlet", visible: :visible)
      expect(page).to have_no_css(".c-routes.--channel > .c-navbar-container", visible: :visible)

      screenshot("#{yield}-closed")

      header.find(".concord-channel-header__menu").click
      panel = find(".hamburger-panel")
      expect(panel).to have_css(".sidebar-section-link[data-link-name='forum-#{category.slug}']")
      expect(panel).to have_css(".concord-server-header")
      expect(panel).to have_no_css(".concord-user-panel", visible: :visible)
      # Let the slide-in finish before the screenshot.
      expect(page).to have_css(".hamburger-panel .concord-server-header__name", visible: :visible)
      sleep 0.5 if ENV["DCCK_SCREENSHOTS"]
      screenshot(yield)

      panel.find(".sidebar-section-link[data-link-name='forum-#{category.slug}']").click
      expect(page).to have_current_path(%r{/c/#{category.slug}/#{category.id}})
      expect(page).to have_no_css(".hamburger-panel")

      header.find(".concord-channel-header__user").click
      menu = find(".user-menu-dropdown-wrapper .user-menu", visible: :visible)
      expect(menu).to have_css("#user-menu-button-profile")
      sleep 0.5 if ENV["DCCK_SCREENSHOTS"]
      screenshot("#{yield}-user-menu")

      # It covers the header, so it closes from the shade beside it.
      find(".header-cloak").click(x: 10, y: 300)
      expect(page).to have_no_css(".user-menu-dropdown-wrapper")
    end

    it "keeps the header's buttons on screen with a long title", mobile: true do
      topic =
        Fabricate(
          :post,
          topic:
            Fabricate(
              :topic,
              category:,
              title: "What are the very best campfire songs everyone should know",
            ),
        ).topic
      visit(topic.relative_url)

      header = find(".concord-channel-header")
      expect(header).to have_css(".concord-channel-header__user")
      right = page.evaluate_script(<<~JS)
        document.querySelector(".concord-channel-header__user").getBoundingClientRect().right
      JS
      expect(right).to be <= page.evaluate_script("window.innerWidth")
      screenshot("mobile-long-title")
    end

    it "puts the user's status emoji on the header's avatar on phones", mobile: true do
      SiteSetting.enable_user_status = true
      admin.set_status!("Out camping", "tent")
      visit("/latest")

      expect(page).to have_css(".concord-channel-header__user .user-status-background")
      avatar, status = page.evaluate_script(<<~JS)
        [".concord-channel-header__user .avatar", ".concord-channel-header__user .user-status-background"]
          .map((s) => { const r = document.querySelector(s).getBoundingClientRect(); return { right: r.right, bottom: r.bottom }; })
      JS
      expect(status["right"]).to be_within(4).of(avatar["right"])
      expect(status["bottom"]).to be_within(2).of(avatar["bottom"])
      screenshot("mobile-header-status")
    end

    it "slides the member list in from the right on phones", mobile: true do
      visit("/chat/c/hangout/#{chat_channel.id}")

      expect(page).to have_no_css(".concord-member-list")
      find(".concord-channel-header [data-action-id='member-list']").click
      list = find(".concord-member-list.--slide-in")
      # Members load before chat's presence does, so admin is listed offline
      # first and then re-rendered among the online; wait for that, or the
      # click below can land on the row being replaced.
      expect(list).to have_css(
        ".concord-member-list__member:not(.--offline)[data-username='#{admin.username}']",
      )
      expect(page).to have_no_css("body.concord-member-list-open")
      sleep 0.5 if ENV["DCCK_SCREENSHOTS"]
      screenshot("mobile-member-list")

      list.find("[data-username='#{admin.username}'] .concord-member-list__name").click
      expect(page).to have_css(".user-card")
      expect(page).to have_no_css(".concord-member-list")
    end

    it "searches from the full search page on phones", mobile: true do
      visit("/latest")

      find(".concord-channel-header__search").click
      expect(page).to have_current_path(%r{^/search})
      expect(page).to have_css(".full-page-search")
      expect(page).to have_no_css(".concord-search-panel")
    end

    it "searches the channel's messages in a row under the header on phones", mobile: true do
      chat_channel.add(admin)
      Fabricate(:chat_message, chat_channel:, user: admin, message: "hello there")
      visit("/chat/c/-/#{chat_channel.id}")

      header = find(".concord-channel-header")
      header.find(".concord-channel-header__search").click

      expect(header).to have_css(".concord-channel-header__name", text: "hangout")
      # Concord's row, not chat's own bar, which the theme keeps hidden.
      expect(page).to have_no_css(".c-routes.--channel > .c-navbar-container", visible: :visible)
      expect(page).to have_css(".concord-channel-header__search-row .chat-channel__filter-bar")
      expect(page).to have_css(".concord-channel-header__search-row input:focus")
      expect(page.evaluate_script(<<~JS)).to eq("solid")
        getComputedStyle(document.querySelector(".chat-channel__filter-bar .filter-input-container")).outlineStyle
      JS
      # The header's colours, not the page's: core paints the header with
      # --header_background, so everything reading on it takes that family.
      expect(page.evaluate_script(<<~JS)).to eq({ "background" => true, "text" => true })
        (() => {
          const probe = (property) => {
            const el = document.createElement("div");
            el.style.color = `var(${property})`;
            document.body.append(el);
            const color = getComputedStyle(el).color;
            el.remove();
            return color;
          };
          const row = document.querySelector(".concord-channel-header__search-row");
          const name = document.querySelector(".concord-channel-header__name");
          return {
            background: getComputedStyle(row).backgroundColor === probe("--header_background"),
            text: getComputedStyle(name).color === probe("--header_primary"),
          };
        })()
      JS

      geometry = page.evaluate_script(<<~JS)
        (() => {
          const box = (s) => {
            const r = document.querySelector(s).getBoundingClientRect();
            return { top: r.top, bottom: r.bottom, left: r.left, height: r.height };
          };
          return {
            header: box(".d-header"),
            row: box(".concord-channel-header__search-row"),
            channel: box(".chat-channel"),
            composer: box(".chat-composer"),
            height: window.innerHeight,
          };
        })()
      JS
      # The row hangs full width under the header, and the page drops below it:
      # the channel still ends at the window's bottom, so the composer is not
      # left hanging where the row's room was taken.
      expect(geometry["row"]["top"]).to be_within(1).of(geometry["header"]["bottom"])
      expect(geometry["row"]["left"]).to eq(0)
      expect(geometry["channel"]["top"]).to be_within(1).of(geometry["row"]["bottom"])
      expect(geometry["channel"]["bottom"]).to be_within(2).of(geometry["height"])
      expect(geometry["composer"]["bottom"]).to be <= geometry["height"]
      screenshot("mobile-chat-search")

      header.find(".concord-channel-header__search").click
      expect(page).to have_no_css(".chat-channel__filter-bar")
      expect(page).to have_no_css("body.concord-chat-search-row")
    end

    it "keeps the search row where the site header hosts chat's navbar on phones", mobile: true do
      SiteSetting.mobile_footer_navigation = true
      chat_channel.add(admin)
      Fabricate(:chat_message, chat_channel:, user: admin, message: "hello there")
      visit("/chat/c/-/#{chat_channel.id}")

      # Chat hands its navbar to the site header, whose contents Concord hides,
      # so the search would go missing in there.
      expect(page).to have_css(".c-routes.--channel.--navbar-in-header")
      before = channel_box

      header = find(".concord-channel-header")
      header.find(".concord-channel-header__search").click

      expect(page).to have_css(".concord-channel-header__search-row input:focus")
      expect(page).to have_no_css(".c-header.--site .chat-channel__filter-bar", visible: :visible)
      geometry = page.evaluate_script(<<~JS)
        (() => {
          const row = document.querySelector(".concord-channel-header__search-row");
          const input = row.querySelector("input").getBoundingClientRect();
          const header = document.querySelector(".d-header").getBoundingClientRect();
          return {
            inputBelowHeader: input.top >= header.bottom,
            inputHeight: Math.round(input.height),
            rowTop: row.getBoundingClientRect().top,
            rowHeight: row.getBoundingClientRect().height,
            headerBottom: header.bottom,
          };
        })()
      JS
      expect(geometry["inputBelowHeader"]).to eq(true)
      expect(geometry["inputHeight"]).to be > 0
      expect(geometry["rowTop"]).to be_within(1).of(geometry["headerBottom"])
      # The row costs the channel its top, not its bottom: the page drops under
      # the row rather than being shortened by it twice over.
      after = channel_box
      expect(after["top"]).to be_within(1).of(geometry["rowTop"] + geometry["rowHeight"])
      expect(after["bottom"]).to be_within(1).of(before["bottom"])
      screenshot("mobile-chat-search-tab-bar")
    end

    it "folds a channel's extra actions into a more menu on phones", mobile: true do
      visit("/chat/c/hangout/#{chat_channel.id}")

      header = find(".concord-channel-header")
      expect(header).to have_css(".concord-channel-header__name", text: "hangout")
      expect(header).to have_no_css("[data-action-id='pins']", visible: :visible)
      expect(header).to have_no_css("[data-action-id='settings']", visible: :visible)
      expect(header).to have_css("[data-action-id='member-list']", visible: :visible)
      # The menu leads the row's buttons.
      expect(
        header.first(".concord-channel-header__actions > .btn", visible: :visible)[:class],
      ).to include("concord-channel-header__more")

      header.find(".concord-channel-header__more").click
      menu = find(".concord-action-menu")
      expect(menu).to have_css("[data-item-id='pins']")
      expect(menu).to have_css("[data-item-id='settings']")
      screenshot("mobile-more-menu")

      menu.find("[data-item-id='pins']").click
      expect(page).to have_current_path(%r{/chat/c/hangout/#{chat_channel.id}/pins})
    end

    it "keeps a lone action in the header row on phones", mobile: true do
      visit("/c/#{category.slug}/#{category.id}")

      header = find(".concord-channel-header")
      expect(header).to have_css("[data-action-id='settings']", visible: :visible)
      expect(header).to have_no_css(".concord-channel-header__more")
    end

    it "keeps the server name at the top of the channel list on phones", mobile: true do
      30.times { |i| Fabricate(:category, name: "Campsite #{i.to_s.rjust(2, "0")}") }
      visit("/latest")
      find(".concord-channel-header__menu").click
      expect(page).to have_css(".hamburger-panel .concord-server-header__name", visible: :visible)

      offsets = page.evaluate_script(<<~JS)
        (() => {
          const name = document.querySelector(".hamburger-panel .concord-server-header");
          let scroller = name.parentElement;
          while (scroller && scroller.scrollHeight <= scroller.clientHeight) {
            scroller = scroller.parentElement;
          }
          const before = name.getBoundingClientRect().top;
          scroller.scrollTop = 600;
          return [before, name.getBoundingClientRect().top, scroller.scrollTop];
        })()
      JS
      expect(offsets.last).to be > 0
      expect(offsets[1]).to be_within(1).of(offsets.first)
      sleep 0.5 if ENV["DCCK_SCREENSHOTS"]
      screenshot("mobile-sticky-name")
    end

    it "slides the channel list in on a slow phone", mobile: true do
      20.times { |i| Fabricate(:category, name: "Campsite #{i.to_s.rjust(2, "0")}") }
      visit("/latest")
      menu = find(".concord-channel-header__menu")
      page.driver.with_browser_page do |browser_page|
        session = browser_page.context.new_cdp_session(browser_page)
        session.send_message("Emulation.setCPUThrottlingRate", params: { rate: 6 })
      end

      # Where the list is drawn each frame once its channels are in it.
      page.execute_script(<<~JS, menu)
        window.__dcckFrames = [];
        const record = () => {
          const panel = document.querySelector(".hamburger-panel .menu-panel");
          if (panel?.querySelector(".sidebar-section-link")) {
            window.__dcckFrames.push(Math.round(panel.getBoundingClientRect().left));
          }
          if (window.__dcckFrames.at(-1) !== 0) {
            requestAnimationFrame(record);
          }
        };
        arguments[0].click();
        requestAnimationFrame(record);
      JS

      expect(page).to have_css(".hamburger-panel .sidebar-section-link")
      try_until_success { expect(page.evaluate_script("window.__dcckFrames.at(-1)")).to eq(0) }
      frames = page.evaluate_script("window.__dcckFrames")
      expect(frames.count { |left| left < 0 }).to be > 3
    end

    it "closes the channel list when the server menu navigates on phones", mobile: true do
      visit("/latest")
      find(".concord-channel-header__menu").click
      find(".hamburger-panel .concord-server-header__name").click
      find(".concord-action-menu .btn", text: "About").click

      expect(page).to have_current_path("/about")
      expect(page).to have_no_css(".hamburger-panel")
      expect(
        page.evaluate_script("document.documentElement.classList.contains('scroll-lock')"),
      ).to eq(false)
    end

    it "scrolls the current channel into view in the channel list on phones", mobile: true do
      campsites =
        40.times.map { |i| Fabricate(:category, name: "Campsite #{i.to_s.rjust(2, "0")}") }
      visit(campsites.last.url)
      find(".concord-channel-header__menu").click

      expect(page).to have_css(".hamburger-panel .sidebar-section-link.active")
      sleep 0.5
      expect(row_in_view?(".hamburger-panel")).to eq(true)
      screenshot("mobile-active-in-view")
    end

    it "opens a channel's menu with a long press on phones", mobile: true do
      visit("/latest")
      find(".concord-channel-header__menu").click
      row = find(".hamburger-panel .sidebar-section-link[data-link-name='text-hangout']")

      page.execute_script(<<~JS, row)
        const row = arguments[0];
        const rect = row.getBoundingClientRect();
        const at = { bubbles: true, pointerType: "touch", clientX: rect.left + 20, clientY: rect.top + 10 };
        row.dispatchEvent(new PointerEvent("pointerdown", at));
        window.__dcckRelease = () => {
          row.dispatchEvent(new PointerEvent("pointerup", at));
          row.click();
        };
      JS
      expect(page).to have_css(".concord-action-menu .btn", text: "Mark as read")
      page.execute_script("window.__dcckRelease()")

      expect(page).to have_current_path("/latest")
      expect(page).to have_css(".concord-action-menu .btn", text: "Mark as read")
      screenshot("mobile-long-press")
      labels_left = page.evaluate_script(<<~JS)
        [...document.querySelectorAll(".concord-action-menu .btn .d-button-label")].map((l) => Math.round(l.getBoundingClientRect().left))
      JS
      expect(labels_left.uniq.size).to eq(1)
    end

    it "opens the channel list from the header on phones", mobile: true do
      opens_channel_list_from_header { "mobile" }
    end

    it "opens the channel list from the header in a narrow window" do
      resize_window(width: 700) { opens_channel_list_from_header { "narrow" } }
    end

    it "shows sidebar-footer-actions connectors in the slide-in panel on phones", mobile: true do
      component = Fabricate(:theme, component: true)
      Fabricate(
        :theme_field,
        theme: component,
        type_id: ThemeField.types[:js],
        target_id: Theme.targets[:extra_js],
        name: "discourse/api-initializers/test-sidebar-footer-action.gjs",
        value: <<~GJS,
          import { apiInitializer } from "discourse/lib/api";

          export default apiInitializer((api) => {
            api.renderInOutlet(
              "sidebar-footer-actions",
              <template>
                <button
                  class="btn-flat sidebar-footer-actions-button test-sidebar-footer-action"
                  type="button"
                >
                  Custom action
                </button>
              </template>
            );
          });
        GJS
      )
      theme.add_relative_theme!(:child, component)

      visit("/latest")
      find(".concord-channel-header__menu").click

      panel = find(".hamburger-panel")
      expect(panel).to have_css(
        ".concord-user-panel .sidebar-footer-actions .test-sidebar-footer-action",
      )
      expect(page).to have_css(".test-sidebar-footer-action", count: 1, visible: :all)
      expect(page).to have_no_css(".sidebar-footer-wrapper", visible: :all)
      expect(panel).to have_no_css(".concord-user-panel__me", visible: :visible)
      expect(panel).to have_no_css(".concord-user-panel__notifications", visible: :visible)
    end
  end
end
