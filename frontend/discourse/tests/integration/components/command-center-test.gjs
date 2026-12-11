import {
  click,
  fillIn,
  find,
  findAll,
  render,
  settled,
  triggerEvent,
  triggerKeyEvent,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import {
  registerCommandCenterAction,
  registerCommandCenterProvider,
} from "discourse/lib/command-center/registry";
import CommandCenter from "discourse/static/command-center/components/command-center";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

module("Integration | Component | CommandCenter", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    pretender.get("/u/search/users", () => response({ users: [], groups: [] }));
  });

  test("filters results with fuzzy matching, has no space after highlight, and escapes HTML safely", async function (assert) {
    registerCommandCenterProvider({
      id: "test-items",
      modes: ["default", "commands"],
      getItems() {
        return [
          {
            id: "test:xss",
            label: "<script>alert(1)</script> topic",
            group: "actions",
            modes: ["default", "commands"],
            perform: () => {},
          },
          {
            id: "test:cat",
            label: "Catalog overview",
            group: "navigation",
            modes: ["default"],
            url: "/test-catalog",
          },
        ];
      },
    });

    await render(<template><CommandCenter /></template>);

    assert
      .dom(".command-center__modes")
      .doesNotExist("does not render mode chips bar");
    assert
      .dom(".command-center__footer")
      .doesNotExist("does not render footer hints bar");

    await fillIn(".command-center__input", "cat");

    assert
      .dom('[data-command-id="test:cat"] mark.command-center__highlight')
      .hasText("Cat", "highlights matched substring");
    assert.strictEqual(
      document.querySelector(
        '[data-command-id="test:cat"] .command-center__item-label'
      ).textContent,
      "Catalog overview",
      "renders no extra whitespace after highlight"
    );

    await fillIn(".command-center__input", "script");

    assert
      .dom('[data-command-id="test:xss"] mark.command-center__highlight')
      .hasText("script", "highlights matched substring on XSS label");
    assert
      .dom('[data-command-id="test:xss"] script')
      .doesNotExist("does not inject unescaped HTML tags");
  });

  test("matches commands and tags in main flow without scope pills", async function (assert) {
    registerCommandCenterProvider({
      id: "test-main-flow",
      modes: ["default", "commands", "entities"],
      getItems() {
        return [
          {
            id: "action:test-logout",
            label: "Log out",
            group: "actions",
            modes: ["default", "commands"],
            perform: () => {},
          },
          {
            id: "tag:monkey",
            label: "monkey",
            group: "tags",
            modes: ["default", "entities"],
            url: "/tag/monkey",
          },
        ];
      },
    });

    await render(<template><CommandCenter /></template>);

    await fillIn(".command-center__input", "> log out");
    assert
      .dom(".command-center__scope-label")
      .doesNotExist("does not convert > prefix into a scope pill");
    assert
      .dom(".command-center__input")
      .hasValue("> log out", "keeps raw input text");
    assert
      .dom('[data-command-id="action:test-logout"]')
      .exists("matches command with > prefix in main flow");

    await fillIn(".command-center__input", "#monkey");
    assert
      .dom('[data-command-id="tag:monkey"]')
      .exists("matches tag with # prefix in main flow");

    await fillIn(".command-center__input", "monkey");
    assert
      .dom('[data-command-id="tag:monkey"]')
      .exists("matches tag directly without prefix");
  });

  test("navigates with arrow keys and handles nested sub-menus", async function (assert) {
    const childSpy = sinon.spy();
    const closeSpy = sinon.spy();

    registerCommandCenterAction({
      id: "test:submenu-parent",
      label: "Theme choices",
      children: [
        {
          id: "test:child-a",
          label: "Choice Alpha",
          perform: childSpy,
        },
        {
          id: "test:child-b",
          label: "Choice Beta",
          perform: () => {},
        },
      ],
    });

    await render(
      <template><CommandCenter @closeModal={{closeSpy}} /></template>
    );

    await fillIn(".command-center__input", "Theme choices");
    await triggerKeyEvent(".command-center__input", "keydown", "Enter");

    assert
      .dom(".command-center__scope-label")
      .hasText("Theme choices", "drills into nested sub-menu on Enter");
    assert
      .dom('[data-command-id="test:child-a"]')
      .hasClass("is-selected", "selects first sub-menu item");

    await triggerKeyEvent(".command-center__input", "keydown", "ArrowDown");
    assert
      .dom('[data-command-id="test:child-b"]')
      .hasClass("is-selected", "ArrowDown moves selection to next item");

    await triggerKeyEvent(".command-center__input", "keydown", "ArrowUp");
    assert
      .dom('[data-command-id="test:child-a"]')
      .hasClass("is-selected", "ArrowUp moves selection back");

    await triggerKeyEvent(".command-center__input", "keydown", "Escape");
    assert
      .dom(".command-center__scope-label")
      .doesNotExist("Escape pops sub-menu back to root view");
    assert.true(
      closeSpy.notCalled,
      "Escape from sub-menu does not close the modal"
    );

    await fillIn(".command-center__input", "Theme choices");
    await triggerKeyEvent(".command-center__input", "keydown", "Enter");
    await triggerKeyEvent(".command-center__input", "keydown", "Enter");

    assert.true(childSpy.calledOnce, "executes selected sub-menu command");
    assert.true(closeSpy.calledOnce, "closes palette after executing command");
  });

  test("caches sync evaluation across selection changes and cancels stale async rows cleanly", async function (assert) {
    const syncSpy = sinon.spy();
    let resolveDelayedAsync;

    registerCommandCenterProvider({
      id: "sync-spy",
      modes: ["default"],
      getItems() {
        syncSpy();
        return [
          {
            id: "sync:alpha",
            label: "Sync Alpha",
            group: "actions",
            perform: () => {},
          },
          {
            id: "sync:beta",
            label: "Sync Alpha Two",
            group: "actions",
            perform: () => {},
          },
          {
            id: "sync:submenu",
            label: "Sync Zeta Submenu",
            group: "actions",
            children: [
              {
                id: "sync:subchild",
                label: "Sub Child",
                perform: () => {},
              },
            ],
          },
        ];
      },
    });

    registerCommandCenterProvider({
      id: "delayed-async",
      async: true,
      modes: ["default"],
      getItems(query) {
        if (query === "first") {
          return Promise.resolve([
            {
              id: "async:first",
              label: "First Remote Result",
              group: "topics",
              url: "/t/first/1",
            },
          ]);
        }

        if (query === "sync") {
          return new Promise((resolve) => {
            resolveDelayedAsync = () =>
              resolve([
                {
                  id: "async:late",
                  label: "Sync Late Contextual",
                  group: "contextual",
                  url: "/t/late/2",
                },
              ]);
          });
        }

        return Promise.resolve([]);
      },
    });

    await render(<template><CommandCenter /></template>);

    await fillIn(".command-center__input", "first");
    assert
      .dom('[data-command-id="async:first"]')
      .exists("renders initial async result");

    const callsBeforeMove = syncSpy.callCount;
    await fillIn(".command-center__input", "sync");

    assert
      .dom('[data-command-id="async:first"]')
      .doesNotExist("clears previous query async results immediately on input");

    const callsAfterQuery = syncSpy.callCount;
    assert.strictEqual(
      callsAfterQuery,
      callsBeforeMove + 1,
      "evaluates sync providers once for the new query"
    );

    await triggerKeyEvent(".command-center__input", "keydown", "ArrowDown");
    await triggerKeyEvent(".command-center__input", "keydown", "ArrowUp");
    assert.strictEqual(
      syncSpy.callCount,
      callsAfterQuery,
      "caches sync evaluation across selection changes without re-running providers"
    );

    await triggerKeyEvent(".command-center__input", "keydown", "ArrowDown");
    assert
      .dom('[data-command-id="sync:beta"]')
      .hasClass(
        "is-selected",
        "selects second sync item before async resolves"
      );

    resolveDelayedAsync();
    await settled();

    assert
      .dom('[data-command-id="sync:beta"]')
      .hasClass(
        "is-selected",
        "preserves selected item by id when delayed async results merge"
      );
    assert
      .dom('[data-command-id="async:late"]')
      .exists("renders delayed async item");

    await fillIn(".command-center__input", "");
    await fillIn(".command-center__input", "sync");
    await triggerKeyEvent(".command-center__input", "keydown", "ArrowDown");
    await triggerKeyEvent(".command-center__input", "keydown", "ArrowDown");
    await triggerKeyEvent(".command-center__input", "keydown", "Enter");
    resolveDelayedAsync();
    await settled();
    assert
      .dom('[data-command-id="sync:subchild"]')
      .exists("stays cleanly inside sub-menu and cancels pending async search");
    assert
      .dom('[data-command-id="async:late"]')
      .doesNotExist("does not merge cancelled async result into sub-menu");
  });

  test("ignores IME composition keydown events and announces empty async results with accessible labels", async function (assert) {
    const performSpy = sinon.spy();
    const a11y = this.owner.lookup("service:a11y");
    const announceSpy = sinon.spy(a11y, "announce");

    pretender.get("/tags/filter/search", () => response({ results: [] }));

    registerCommandCenterAction({
      id: "test:ime-action",
      label: "Compose Target",
      perform: performSpy,
    });

    await render(<template><CommandCenter /></template>);
    assert
      .dom(".command-center__input")
      .hasAria("label", i18n("command_center.placeholder"));
    assert
      .dom("#command-center-listbox")
      .hasAria("label", i18n("command_center.modal_title"));

    await fillIn(".command-center__input", "Compose Target");

    const input = find(".command-center__input");
    const composingEnter = new KeyboardEvent("keydown", {
      key: "Enter",
      keyCode: 229,
      bubbles: true,
    });
    input.dispatchEvent(composingEnter);
    assert.true(
      performSpy.notCalled,
      "does not execute command during IME composition"
    );

    await fillIn(".command-center__input", "#zzznoresults");
    assert.true(
      announceSpy.calledWith(
        i18n("command_center.no_results", { query: "#zzznoresults" }),
        "polite"
      ),
      "announces empty async results after loading finishes"
    );
  });

  test("renders colored icons with badges, active image avatars, text counters, and emojis", async function (assert) {
    registerCommandCenterProvider({
      id: "prefix-rendering",
      modes: ["default"],
      getItems() {
        return [
          {
            id: "prefix:icon",
            label: "Icon Item",
            group: "actions",
            modes: ["default"],
            prefixType: "icon",
            prefixValue: "comments",
            prefixColor: "0088cc",
            prefixBadge: "lock",
            url: "/icon-item",
          },
          {
            id: "prefix:image",
            label: "Image Item",
            group: "actions",
            modes: ["default"],
            prefixType: "image",
            prefixValue: "/images/avatar.png",
            prefixActive: true,
            url: "/image-item",
          },
          {
            id: "prefix:text",
            label: "Text Item",
            group: "actions",
            modes: ["default"],
            prefixType: "text",
            prefixValue: "4",
            url: "/text-item",
          },
          {
            id: "prefix:emoji",
            label: "Emoji Item",
            group: "actions",
            modes: ["default"],
            prefixType: "emoji",
            prefixValue: "heart",
            url: "/emoji-item",
          },
        ];
      },
    });

    await render(<template><CommandCenter /></template>);
    await fillIn(".command-center__input", "Item");

    assert
      .dom('[data-command-id="prefix:icon"] .d-icon-comments')
      .exists("renders custom prefix icon");
    assert
      .dom(
        '[data-command-id="prefix:icon"] .command-center__item-badge.d-icon-lock'
      )
      .exists("renders prefix badge icon");
    assert.strictEqual(
      getComputedStyle(
        find('[data-command-id="prefix:icon"] .command-center__item-icon')
      ).color,
      "rgb(0, 136, 204)",
      "applies sanitized prefixColor to icon container"
    );

    assert
      .dom(
        '[data-command-id="prefix:image"] img.command-center__item-image.is-active'
      )
      .hasAttribute(
        "src",
        "/images/avatar.png",
        "renders active image prefix with src"
      );

    assert
      .dom('[data-command-id="prefix:text"] .command-center__item-text')
      .hasText("4", "renders text prefix counter");

    assert
      .dom(
        '[data-command-id="prefix:emoji"] .command-center__item-emoji .emoji[title="heart"]'
      )
      .exists("renders emoji prefix");
  });

  test("truncates long submenu scope pills so input stays usable on narrow viewports", async function (assert) {
    const longGroupName =
      "Very Long Community Working Group Design Architecture Engineering Discussion Team Name";

    registerCommandCenterAction({
      id: "long-scope-group",
      label: longGroupName,
      children: [
        { id: "long-scope-child", label: "Child action", url: "/g/x" },
      ],
    });

    await render(
      <template>
        <div style="width: 320px;">
          <CommandCenter />
        </div>
      </template>
    );

    await fillIn(".command-center__input", "Very Long");
    await click('[data-command-id="long-scope-group"]');

    const scopeWidth = find(".command-center__scope").offsetWidth;
    const inputWidth = find(".command-center__input").offsetWidth;
    const labelStyle = getComputedStyle(find(".command-center__scope-label"));

    assert.true(
      scopeWidth <= 170,
      "constrains scope pill width inside narrow container"
    );
    assert.true(
      inputWidth >= 90,
      "preserves usable filter input width alongside long scope pill"
    );
    assert.strictEqual(
      labelStyle.textOverflow,
      "ellipsis",
      "applies ellipsis truncation to scope pill label"
    );
  });

  test("dismisses modal via closeModal on Escape even when search input has text", async function (assert) {
    const closeSpy = sinon.spy();

    await render(
      <template><CommandCenter @closeModal={{closeSpy}} /></template>
    );
    await fillIn(".command-center__input", "alice");
    await triggerKeyEvent(".command-center__input", "keydown", "Escape");

    assert.true(
      closeSpy.calledOnce,
      "invokes closeModal when pressing Escape inside focused non-empty input"
    );
  });

  test("locks group order on ArrowDown or pointermove so late async results append below", async function (assert) {
    let resolveDelayedAsync;

    registerCommandCenterProvider({
      id: "sync-order-test",
      modes: ["default"],
      getItems() {
        return [
          {
            id: "sync:nav-1",
            label: "Helena overview",
            group: "navigation",
            url: "/helena-1",
          },
          {
            id: "sync:nav-2",
            label: "Helena settings",
            group: "navigation",
            url: "/helena-2",
          },
        ];
      },
    });

    registerCommandCenterProvider({
      id: "late-user-test",
      async: true,
      modes: ["default"],
      getItems(query) {
        if (query.trim() === "helena") {
          return new Promise((resolve) => {
            resolveDelayedAsync = () =>
              resolve([
                {
                  id: "user:helena",
                  label: "helena",
                  group: "users",
                  url: "/u/helena",
                },
              ]);
          });
        }

        return Promise.resolve([]);
      },
    });

    await render(<template><CommandCenter /></template>);
    await fillIn(".command-center__input", "helena");

    await triggerKeyEvent(".command-center__input", "keydown", "ArrowDown");
    assert
      .dom('[data-command-id="sync:nav-2"]')
      .hasClass("is-selected", "highlights second sync item on ArrowDown");

    resolveDelayedAsync();
    await settled();

    const groupsAfterArrow = findAll(".command-center__group").map(
      (element) => element.dataset.group
    );
    assert.true(
      groupsAfterArrow.indexOf("navigation") <
        groupsAfterArrow.indexOf("users"),
      "keeps already-rendered navigation group above late direct user match after ArrowDown"
    );
    assert
      .dom('[data-command-id="sync:nav-2"]')
      .hasClass(
        "is-selected",
        "does not hijack selection after ArrowDown lock"
      );

    await fillIn(".command-center__input", "other");
    resolveDelayedAsync = null;
    await fillIn(".command-center__input", "helena");

    await triggerEvent(".command-center__results", "pointermove");
    resolveDelayedAsync();
    await settled();

    const groupsAfterPointer = findAll(".command-center__group").map(
      (element) => element.dataset.group
    );
    assert.true(
      groupsAfterPointer.indexOf("navigation") <
        groupsAfterPointer.indexOf("users"),
      "keeps already-rendered navigation group above late async match after pointermove"
    );
  });

  test("retains matching stale async results across query refinement", async function (assert) {
    let resolveFollowUp;

    registerCommandCenterProvider({
      id: "refine-async-test",
      async: true,
      modes: ["default"],
      getItems(query) {
        if (query === "ele") {
          return Promise.resolve([
            {
              id: "async:elena",
              label: "elena",
              group: "users",
              url: "/u/elena",
            },
          ]);
        }

        if (query === "elen") {
          return new Promise((resolve) => {
            resolveFollowUp = () =>
              resolve([
                {
                  id: "async:elena",
                  label: "elena",
                  group: "users",
                  url: "/u/elena",
                },
              ]);
          });
        }

        return Promise.resolve([]);
      },
    });

    await render(<template><CommandCenter /></template>);
    await fillIn(".command-center__input", "ele");

    assert
      .dom('[data-command-id="async:elena"]')
      .exists("renders initial async result");
    assert
      .dom('[data-command-id="search:all:ele"]')
      .exists("renders initial search fallback result");

    await fillIn(".command-center__input", "elen");

    assert
      .dom('[data-command-id="async:elena"]')
      .exists("keeps matching async item visible while refinement is pending");
    assert
      .dom('[data-command-id="async:elena"] mark.command-center__highlight')
      .hasText("elen", "re-highlights stale match for the refined query");
    assert
      .dom('[data-command-id="search:all:ele"]')
      .doesNotExist("drops stale search fallback item during refinement");

    resolveFollowUp();
    await settled();

    await fillIn(".command-center__input", "zzunrelated");
    assert
      .dom('[data-command-id="async:elena"]')
      .doesNotExist("drops non-matching async item immediately on new query");
  });

  test("appends slow async provider results below fast results", async function (assert) {
    registerCommandCenterProvider({
      id: "fast-entity-test",
      async: true,
      priority: 10,
      slow: false,
      modes: ["default"],
      getItems() {
        return Promise.resolve([
          {
            id: "fast:item",
            label: "zzprobe",
            group: "users",
            url: "/u/zzprobe",
          },
        ]);
      },
    });

    registerCommandCenterProvider({
      id: "slow-contextual-test",
      async: true,
      priority: 20,
      slow: true,
      modes: ["default"],
      async getItems() {
        await Promise.resolve();
        return [
          {
            id: "slow:contextual",
            label: "zzprobe topic",
            group: "contextual",
            url: "/t/zzprobe/1",
          },
        ];
      },
    });

    await render(<template><CommandCenter /></template>);
    await fillIn(".command-center__input", "zzprobe");
    await waitUntil(() => find('[data-command-id="slow:contextual"]'));

    const groups = findAll(".command-center__group").map(
      (element) => element.dataset.group
    );
    assert.true(groups.includes("users"), "renders fast async group");
    assert.true(groups.includes("contextual"), "renders slow async group");
    assert.true(
      groups.indexOf("users") < groups.indexOf("contextual"),
      "appends slow provider below already-rendered fast group despite higher normal priority"
    );
  });

  test("renders category emoji, icon color, swatch gradients, and lock badges", async function (assert) {
    this.siteSettings.enable_emoji = true;
    this.site.set("categories", [
      {
        id: 41,
        name: "Ops Icon",
        slug: "ops-icon",
        style_type: "icon",
        icon: "wrench",
        color: "E45735",
        read_restricted: true,
      },
      {
        id: 42,
        name: "Site Feedback",
        slug: "site-feedback",
        style_type: "emoji",
        emoji: "thought_balloon",
        color: "808281",
        read_restricted: false,
      },
      {
        id: 43,
        name: "Staff",
        slug: "staff",
        style_type: "emoji",
        emoji: "shield",
        color: "E45735",
        read_restricted: true,
      },
      {
        id: 44,
        name: "Design",
        slug: "design",
        style_type: "square",
        color: "8B5CF6",
        read_restricted: false,
      },
      {
        id: 45,
        name: "Sub Design",
        slug: "sub-design",
        style_type: "square",
        color: "00FF00",
        parent_category_id: 44,
        read_restricted: true,
      },
    ]);

    await render(
      <template><CommandCenter @initialScope="entities" /></template>
    );

    assert
      .dom('[data-command-id="category:41"] .d-icon-wrench')
      .exists("renders category icon");
    assert.strictEqual(
      getComputedStyle(
        find('[data-command-id="category:41"] .command-center__item-icon')
      ).color,
      "rgb(228, 87, 53)",
      "applies category color to icon prefix"
    );
    assert
      .dom(
        '[data-command-id="category:41"] .command-center__item-badge.d-icon-lock'
      )
      .exists("renders lock badge on restricted icon category");

    assert
      .dom(
        '[data-command-id="category:42"] .command-center__item-emoji .emoji[title="thought_balloon"]'
      )
      .exists("renders emoji for emoji-styled category");
    assert
      .dom('[data-command-id="category:42"] .command-center__item-swatch')
      .doesNotExist("does not render square swatch for emoji-styled category");

    assert
      .dom(
        '[data-command-id="category:43"] .command-center__item-emoji .emoji[title="shield"]'
      )
      .exists("renders emoji for restricted emoji category");
    assert
      .dom(
        '[data-command-id="category:43"] .command-center__item-badge.d-icon-lock'
      )
      .exists("renders lock badge on restricted emoji category");

    assert.strictEqual(
      getComputedStyle(
        find('[data-command-id="category:44"] .command-center__item-swatch')
      ).backgroundColor,
      "rgb(139, 92, 246)",
      "renders solid square swatch for square-styled category"
    );

    assert
      .dom('[data-command-id="category:45"] .command-center__item-swatch')
      .hasAttribute(
        "style",
        /linear-gradient\(90deg,\s*#8B5CF6 50%,\s*#00FF00 50%\)/i,
        "renders dual-color square gradient for subcategory"
      );
    assert
      .dom(
        '[data-command-id="category:45"] .command-center__item-badge.d-icon-lock'
      )
      .exists("renders lock badge on restricted square category");
  });
});
