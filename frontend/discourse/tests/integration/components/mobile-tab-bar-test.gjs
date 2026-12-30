import {
  click,
  find,
  findAll,
  render,
  settled,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import MobileTabBar from "discourse/components/mobile-tab-bar";
import MobileTabBarViews from "discourse/components/mobile-tab-bar/views";
import { forceMobile } from "discourse/lib/mobile";
import { withPluginApi } from "discourse/lib/plugin-api";
import {
  SCROLLED_DOWN,
  SCROLLED_UP,
} from "discourse/services/scroll-direction";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dScrollEdges from "discourse/ui-kit/modifiers/d-scroll-edges";
import { i18n } from "discourse-i18n";

function addTabPanel(
  panelKey,
  { primary = false, createActions, ownsRoute, isNestedRoute } = {}
) {
  withPluginApi((api) => {
    api.addSidebarPanel(
      (BaseCustomSidebarPanel) =>
        class extends BaseCustomSidebarPanel {
          key = panelKey;
          hidden = true;

          get mobileTab() {
            return {
              label: panelKey,
              icon: "star",
              url: "/",
              primary,
              createActions,
              ownsRoute,
              isNestedRoute,
            };
          }
        }
    );
  });
}

const tabKeys = () =>
  [
    ...document.querySelectorAll(".mobile-tab-bar__tabs .mobile-tab-bar__tab"),
  ].map((tab) => tab.dataset.key);

module("Integration | Component | mobile-tab-bar", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    forceMobile();
    this.siteSettings.mobile_footer_navigation = true;
    this.currentUser.set("admin", false);
  });

  test("keeps every section in the bar", async function (assert) {
    ["one", "two", "three"].forEach((key) => addTabPanel(key));

    await render(<template><MobileTabBar /></template>);

    assert.deepEqual(tabKeys(), ["main", "one", "two", "three"]);
    assert
      .dom(".mobile-tab-bar__hub")
      .doesNotExist("Eject is exclusive to Hub");
  });

  test("applies the configured tabs and order", async function (assert) {
    ["one", "two", "three", "four"].forEach((key) => addTabPanel(key));
    this.siteSettings.mobile_footer_navigation_tabs = "four|one|three";

    await render(<template><MobileTabBar /></template>);

    assert.deepEqual(
      tabKeys(),
      ["four", "one", "three"],
      "shows only the configured sections in their saved order"
    );
  });

  test("keeps Menu and Create when every tab is hidden", async function (assert) {
    this.currentUser.set("can_create_topic", true);
    this.siteSettings.mobile_footer_navigation_tabs = "";
    addTabPanel("one");

    await render(<template><MobileTabBar /></template>);

    assert.dom(".mobile-tab-bar__tabs").doesNotExist("leaves out the tabs");
    assert.dom(".mobile-tab-bar__menu").exists("keeps the menu button");
    assert.dom(".mobile-tab-bar__create").exists("keeps the create button");
  });

  test("makes the views strip the bar's only row when every tab is hidden", async function (assert) {
    this.currentUser.set("can_create_topic", true);
    this.siteSettings.mobile_footer_navigation_tabs = "";
    addTabPanel("one");

    await render(
      <template>
        <MobileTabBar />
        <MobileTabBarViews>
          <ul class="nav-pills">
            <li><a href="/latest">Latest</a></li>
          </ul>
        </MobileTabBarViews>
      </template>
    );

    const views = find(".mobile-tab-bar__views");
    assert.dom(".mobile-tab-bar").hasClass("--no-tabs");
    assert
      .dom(
        ".mobile-tab-bar__menu + .mobile-tab-bar__views + .mobile-tab-bar__create"
      )
      .exists("the strip runs between the menu and create buttons");
    assert.dom(views).isVisible("a filled strip is the bar's content row");
    assert.strictEqual(
      views.offsetHeight,
      find(".mobile-tab-bar__menu").offsetHeight,
      "the strip takes the full control height instead of the secondary one"
    );
    assert.strictEqual(
      getComputedStyle(views).borderBottomWidth,
      "0px",
      "no row hairline under the only row"
    );

    this.siteSettings.mobile_footer_navigation_tabs = "one";
    await settled();

    assert.strictEqual(
      getComputedStyle(find(".mobile-tab-bar__views")).borderBottomWidth,
      "1px",
      "the hairline returns once the strip stacks under the tabs"
    );
  });

  test("omits a lone Topics tab in a custom list", async function (assert) {
    this.siteSettings.mobile_footer_navigation_tabs = "main";
    addTabPanel("one");

    await render(<template><MobileTabBar /></template>);

    assert
      .dom(".mobile-tab-bar__tabs")
      .doesNotExist("a lone Topics tab uses the menu");
  });

  test("shows every configured section as a tab, however many", async function (assert) {
    ["one", "two", "three", "four"].forEach((key) => addTabPanel(key));
    this.siteSettings.mobile_footer_navigation_tabs = "one|two|three|four|main";

    await render(<template><MobileTabBar /></template>);

    assert.true(
      this.owner.lookup("service:mobile-tab-bar").hasTab("main"),
      "Topics is one of the bar's tabs"
    );
    assert.deepEqual(tabKeys(), ["one", "two", "three", "four", "main"]);
  });

  test("keeps four tabs in sight and scrolls the rest", async function (assert) {
    ["one", "two", "three", "four"].forEach((key) => addTabPanel(key));

    await render(<template><MobileTabBar /></template>);

    assert.deepEqual(tabKeys(), ["main", "one", "two", "three", "four"]);

    const row = find(".mobile-tab-bar__tabs");

    assert.strictEqual(
      getComputedStyle(row).overflowX,
      "auto",
      "the row is a scroll strip"
    );
    const slot = Math.floor(row.clientWidth / (4 + 0.5));
    assert.strictEqual(
      row.style.getPropertyValue("--mobile-tab-bar-tab-slot"),
      `${slot}px`,
      "a tab and a half fill the row, so half of the next one stays in sight"
    );
    assert.strictEqual(
      row.style.getPropertyValue("--mobile-tab-bar-fade-width"),
      `${Math.round(slot * 0.5)}px`,
      "the fade is exactly that peek, so the cue scales with the row"
    );

    // Switching sections re-renders the bar, which rewrites the row's whole
    // style attribute; the measured slot has to survive that
    this.owner.lookup("service:mobile-tab-bar").sectionTabKey = "two";
    await settled();

    assert.true(
      row.getAttribute("style")?.includes("--mobile-tab-bar-tab-slot"),
      "the slot survives a re-render"
    );

    // Narrow the row until the fifth tab no longer fits
    row.style.maxWidth = "20rem";

    await waitUntil(() => row.hasAttribute("data-d-scroll-overflow"), {
      timeout: 2000,
    });

    assert
      .dom(".mobile-tab-bar__tabs[data-d-scroll-overflow]")
      .exists("the row reports its overflow, which drives the edge fade");
    assert.notStrictEqual(
      getComputedStyle(row).maskImage,
      "none",
      "the overflowing end fades instead of cutting off"
    );
  });

  test("marks a section whose tab is scrolled out of view", async function (assert) {
    ["one", "two", "three", "four"].forEach((key) => addTabPanel(key));
    const mobileTabBar = this.owner.lookup("service:mobile-tab-bar");

    await render(<template><MobileTabBar /></template>);

    mobileTabBar.sectionTabKey = "four";
    await settled();

    assert
      .dom(".mobile-tab-bar__tab[data-key='four']")
      .hasClass("--active", "the current section's tab is the active one");
    assert
      .dom(".mobile-tab-bar__tab[data-key='four']")
      .hasAttribute("aria-current", "page");
    assert
      .dom(".mobile-tab-bar__tab[data-key='three']")
      .doesNotHaveClass("--active");
  });

  module("in Discourse Hub", function (hubHooks) {
    hubHooks.beforeEach(function () {
      sinon
        .stub(this.owner.lookup("service:capabilities"), "isAppWebview")
        .value(true);
    });

    test("keeps Eject beside the bar when four sections fit", async function (assert) {
      ["one", "two", "three"].forEach((key) => addTabPanel(key));

      await render(<template><MobileTabBar /></template>);

      assert.deepEqual(
        tabKeys(),
        ["main", "one", "two", "three"],
        "all four slots are available to sections"
      );
      const bar = find(".mobile-tab-bar__controls");
      const eject = find(".mobile-tab-bar__controls + .mobile-tab-bar__hub");
      assert.dom(eject).hasAria("label", i18n("mobile_tab_bar.hub"));
      assert.dom(".d-icon-eject", eject).exists("Eject uses its own button");
      const barBox = bar.getBoundingClientRect();
      const ejectBox = eject.getBoundingClientRect();
      assert.strictEqual(
        Math.round(ejectBox.left),
        Math.round(barBox.right),
        "Eject abuts the bar, its own divider doing the separating"
      );
      assert.strictEqual(ejectBox.top, barBox.top, "both controls share a row");
      assert.strictEqual(
        ejectBox.height,
        barBox.height,
        "both controls share a height"
      );
    });

    test("keeps Eject after Create when sections overflow", async function (assert) {
      ["one", "two", "three", "four"].forEach((key) => addTabPanel(key));
      this.currentUser.set("can_create_topic", true);

      await render(<template><MobileTabBar /></template>);

      assert.deepEqual(
        tabKeys(),
        ["main", "one", "two", "three", "four"],
        "every section is a tab"
      );
      assert
        .dom(".mobile-tab-bar__tabs + .mobile-tab-bar__create")
        .exists("Create follows the navigation tabs");
      assert
        .dom(".mobile-tab-bar__controls + .mobile-tab-bar__hub:last-child")
        .exists("Eject follows the bar");
    });

    test("returns to Hub from the Topics-only layout", async function (assert) {
      this.currentUser.set("can_create_topic", true);
      await render(<template><MobileTabBar /></template>);

      assert
        .dom(".mobile-tab-bar__tabs")
        .doesNotExist("the redundant Topics tab is hidden");
      const eject = find(
        ".mobile-tab-bar__create + .mobile-tab-bar__hub:last-child"
      );
      assert.dom(eject).exists("Eject follows Create");

      try {
        window.ReactNativeWebView = {
          postMessage: (message) => assert.step(message),
        };
        await click(eject);
        assert.verifySteps(
          ['{"dismiss":true}'],
          "Eject asks the app to close the site"
        );
      } finally {
        delete window.ReactNativeWebView;
      }
    });
  });

  test("leads with primary tabs, between the menu and create buttons", async function (assert) {
    this.currentUser.set("can_create_topic", true);
    ["one", "two"].forEach((key) => addTabPanel(key));
    addTabPanel("primary", { primary: true });

    await render(<template><MobileTabBar /></template>);

    assert.deepEqual(tabKeys(), ["main", "primary", "one", "two"]);
    assert
      .dom(".mobile-tab-bar__controls > :first-child")
      .hasClass("mobile-tab-bar__menu", "the menu button leads the bar");
    assert
      .dom(".mobile-tab-bar__controls > :last-child")
      .hasClass("mobile-tab-bar__create", "the create button ends the bar");
  });

  test("puts the current section's Create actions first in the default layout", async function (assert) {
    this.currentUser.setProperties({
      can_create_topic: true,
      can_send_private_messages: false,
    });
    addTabPanel("docs", {
      createActions: [{ label: "New doc", icon: "file", action() {} }],
      ownsRoute: ({ name }) => name === "docs.index",
    });
    sinon.stub(this.owner.lookup("service:router"), "currentRoute").value({
      name: "docs.index",
    });
    await render(<template><MobileTabBar /></template>);

    await click(".mobile-tab-bar__create");

    assert.deepEqual(
      findAll(".mobile-tab-bar__create-action").map((button) =>
        button.textContent.trim()
      ),
      ["New doc", "New topic"],
      "offers the current section's action before the forum's action"
    );
  });

  test("keeps a hidden section's nested navigation and prioritizes its Create actions", async function (assert) {
    this.currentUser.setProperties({
      can_create_topic: true,
      can_send_private_messages: false,
    });
    this.siteSettings.mobile_footer_navigation_tabs = "one";
    addTabPanel("one");
    let created;
    addTabPanel("docs", {
      createActions: [
        { label: "New doc", icon: "file", action: () => (created = "doc") },
      ],
      ownsRoute: ({ name }) => name === "docs.show",
      isNestedRoute: () => true,
    });
    sinon.stub(this.owner.lookup("service:router"), "currentRoute").value({
      name: "docs.show",
    });

    await render(<template><MobileTabBar /></template>);
    const mobileTabBar = this.owner.lookup("service:mobile-tab-bar");
    assert.true(mobileTabBar.isNestedPage, "keeps the section back button");
    assert.true(mobileTabBar.isTitledPage, "keeps the section title");
    assert
      .dom(".mobile-tab-bar__tab.--active")
      .doesNotExist("leaves the bar without an active tab");
    await click(".mobile-tab-bar__create");

    const buttons = [
      ...document.querySelectorAll(".mobile-tab-bar__create-action"),
    ];

    assert.deepEqual(
      buttons.map((button) => button.textContent.trim()),
      ["New doc", "New topic"],
      "puts the hidden current section's action first"
    );

    await click(buttons[0]);

    assert.strictEqual(created, "doc", "runs the hidden section's action");
  });

  test("runs the only create action without a menu", async function (assert) {
    this.currentUser.setProperties({
      can_create_topic: false,
      can_send_private_messages: true,
    });

    await render(<template><MobileTabBar /></template>);

    assert
      .dom(".mobile-tab-bar__create")
      .hasAttribute("aria-label", "New personal message");
  });

  test("opens the forum's menu from the menu button, wherever the user is", async function (assert) {
    addTabPanel("one");
    const mobileTabBar = this.owner.lookup("service:mobile-tab-bar");
    mobileTabBar.sectionTabKey = "one";

    await render(<template><MobileTabBar /></template>);
    await click(".mobile-tab-bar__menu");

    assert.true(this.owner.lookup("service:header").hamburgerVisible);
    assert.strictEqual(
      this.owner.lookup("service:sidebar-state").currentPanel.key,
      "main"
    );
    assert.dom(".mobile-tab-bar__menu").hasAria("expanded", "true");

    await click(".mobile-tab-bar__menu");

    assert.false(this.owner.lookup("service:header").hamburgerVisible);
  });

  test("keeps the forum menu separate from a contextual panel", async function (assert) {
    addTabPanel("one");
    const mobileTabBar = this.owner.lookup("service:mobile-tab-bar");
    await render(<template><MobileTabBar /></template>);

    mobileTabBar.toggleMenu("one");
    await settled();

    assert.strictEqual(
      mobileTabBar.openMenuPanelKey,
      "one",
      "opens the requested panel"
    );
    assert
      .dom(".mobile-tab-bar__menu")
      .hasAria("expanded", "false", "the forum menu stays collapsed");

    await click(".mobile-tab-bar__menu");

    assert.strictEqual(
      mobileTabBar.openMenuPanelKey,
      "main",
      "switches to the forum menu"
    );
    assert
      .dom(".mobile-tab-bar__menu")
      .hasAria("expanded", "true", "the forum menu is expanded");
  });

  test("puts the views slot between the menu and create buttons when Topics is the only section", async function (assert) {
    const mobileTabBar = this.owner.lookup("service:mobile-tab-bar");
    this.currentUser.set("can_create_topic", true);

    await render(<template><MobileTabBar /></template>);

    assert
      .dom(
        ".mobile-tab-bar__menu + .mobile-tab-bar__views + .mobile-tab-bar__create"
      )
      .exists("the views sit between the two actions in keyboard order");
    assert
      .dom(".mobile-tab-bar__tabs")
      .doesNotExist("the Topics tab is redundant");
    assert
      .dom(".mobile-tab-bar__views > *")
      .doesNotExist("the strip waits for a section to fill it");
    assert
      .dom(".mobile-tab-bar__views")
      .isNotVisible("an empty strip stays out of the way");
    assert.strictEqual(
      mobileTabBar.viewsSlot,
      document.querySelector(".mobile-tab-bar__views"),
      "sections render into the strip through the service"
    );
  });

  test("keeps the single row of topic views available while scrolling down", async function (assert) {
    this.currentUser.set("can_create_topic", true);
    this.owner.lookup("service:scroll-direction").lastScrollDirection =
      SCROLLED_DOWN;

    await render(
      <template>
        <MobileTabBar />
        <MobileTabBarViews>
          <ul class="nav-pills">
            <li><a href="/latest">Latest</a></li>
          </ul>
        </MobileTabBarViews>
      </template>
    );

    const views = find(".mobile-tab-bar__views");
    assert.strictEqual(
      getComputedStyle(find(".mobile-tab-bar__menu")).pointerEvents,
      "auto",
      "the menu stays available on lists"
    );
    assert.strictEqual(
      getComputedStyle(find(".mobile-tab-bar__create")).pointerEvents,
      "auto",
      "the create button stays available on lists"
    );
    assert.dom(views).isVisible("the views remain visible");
    assert.strictEqual(
      getComputedStyle(views).pointerEvents,
      "auto",
      "the views still accept taps"
    );
    assert.strictEqual(
      views.offsetHeight,
      find(".mobile-tab-bar__menu").offsetHeight,
      "the views and the menu share a height"
    );
  });

  test("tucks the side buttons while reading a topic and reveals them on scroll up", async function (assert) {
    this.currentUser.set("can_create_topic", true);
    sinon.stub(this.owner.lookup("service:router"), "currentRoute").value({
      name: "topic.show",
    });
    const scrollDirection = this.owner.lookup("service:scroll-direction");
    scrollDirection.lastScrollDirection = SCROLLED_DOWN;

    await render(
      <template>
        <MobileTabBar />
        <MobileTabBarViews>
          <button type="button">Timeline</button>
        </MobileTabBarViews>
      </template>
    );

    const menu = find(".mobile-tab-bar__menu");
    const create = find(".mobile-tab-bar__create");
    assert.strictEqual(
      getComputedStyle(menu).pointerEvents,
      "none",
      "the menu yields to the page"
    );
    assert.strictEqual(
      getComputedStyle(create).pointerEvents,
      "none",
      "the create button yields to the page"
    );
    assert.strictEqual(
      getComputedStyle(find(".mobile-tab-bar__views")).pointerEvents,
      "auto",
      "the timeline stays interactive"
    );

    scrollDirection.lastScrollDirection = SCROLLED_UP;
    await settled();

    assert.strictEqual(
      getComputedStyle(menu).pointerEvents,
      "auto",
      "the menu returns"
    );
    assert.strictEqual(
      getComputedStyle(create).pointerEvents,
      "auto",
      "the create button returns"
    );
  });

  test("shows the review count on the menu button for any reviewer", async function (assert) {
    this.currentUser.set("reviewable_count", 3);
    this.currentUser.set("admin", false);
    this.currentUser.set("moderator", false);
    addTabPanel("one");

    await render(<template><MobileTabBar /></template>);

    assert.dom(".mobile-tab-bar__menu .mobile-tab-bar__count").hasText("3");
    assert
      .dom(".mobile-tab-bar__menu")
      .hasAria(
        "label",
        i18n("mobile_tab_bar.menu_with_reviewables", { count: 3 }),
        "names the count, which the label would otherwise hide"
      );
  });

  test("leaves the review count off the admin tab", async function (assert) {
    this.currentUser.set("reviewable_count", 3);
    this.currentUser.set("admin", true);
    addTabPanel("one");

    await render(<template><MobileTabBar /></template>);

    assert
      .dom(".mobile-tab-bar__tab[data-key='admin'] .mobile-tab-bar__count")
      .doesNotExist();
  });

  test("leaves menu links outside the app to the menu", function (assert) {
    this.currentUser.set("admin", true);
    const mobileTabBar = this.owner.lookup("service:mobile-tab-bar");
    // Production builds return nothing for a URL outside the app, where
    // development ones assert
    sinon.stub(this.owner.lookup("service:router"), "recognize").returns(null);

    assert.false(
      mobileTabBar.leadsToSectionTab({
        href: "https://cdn.example.com/uploads/handbook.pdf",
      }),
      "a file isn't a section's page"
    );
  });

  test("marks the active view in an overflowing RTL strip", async function (assert) {
    await render(
      <template>
        <MobileTabBar />
        <MobileTabBarViews>
          <ul
            class="nav-pills"
            dir="rtl"
            style="width: 160px; flex: none; padding: 0; --d-nav-color--active: rgb(0, 0, 255); --header_primary-very-high: rgb(10, 10, 10);"
            {{dScrollEdges}}
          >
            <li><a class="active" href="/latest">Latest topics</a></li>
            <li><a href="/top">Top topics</a></li>
            <li><a href="/categories">Categories</a></li>
          </ul>
        </MobileTabBarViews>
      </template>
    );

    const active = find(".nav-pills a.active");
    const inactive = find(".nav-pills a:not(.active)");

    assert.notStrictEqual(
      getComputedStyle(active).color,
      getComputedStyle(inactive).color,
      "the active view is set off from the others"
    );
    assert.strictEqual(
      getComputedStyle(active).fontWeight,
      "700",
      "the active view is bold, so it doesn't rely on color alone"
    );
  });
});
