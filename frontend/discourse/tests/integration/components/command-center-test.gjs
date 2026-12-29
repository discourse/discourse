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

  // parity: search.component.results (admin results render like any other)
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
    assert
      .dom(".command-center__anon-cta")
      .doesNotExist("hides anonymous sign-up CTA for logged-in users");

    await fillIn(".command-center__input", "cat");

    assert
      .dom('[data-command-id="test:cat"] mark.command-center__highlight')
      .hasText("Cat", "highlights matched substring");
    assert.strictEqual(
      find('[data-command-id="test:cat"] .command-center__item-label')
        .textContent,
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

  // parity: search.component.keyboard-nav (admin results render like any other)
  test("navigates with arrow keys, handles nested sub-menus, and dismisses on Escape", async function (assert) {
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

    await fillIn(".command-center__input", "alice");
    await triggerKeyEvent(".command-center__input", "keydown", "Escape");
    assert.true(
      closeSpy.calledOnce,
      "invokes closeModal when pressing Escape inside focused non-empty input"
    );

    closeSpy.resetHistory();
    await fillIn(".command-center__input", "Theme choices");
    await triggerKeyEvent(".command-center__input", "keydown", "Enter");
    await triggerKeyEvent(".command-center__input", "keydown", "Enter");

    assert.true(childSpy.calledOnce, "executes selected sub-menu command");
    assert.true(closeSpy.calledOnce, "closes palette after executing command");
  });

  test("caches sync evaluation, cancels async on submenu, and retains matching stale async results on refinement", async function (assert) {
    const syncSpy = sinon.spy();
    let resolveDelayedAsync;
    let resolveFollowUp;

    registerCommandCenterProvider({
      id: "sync-spy",
      modes: ["default"],
      getItems() {
        syncSpy();
        const noop = () => {};
        return [
          {
            id: "sync:alpha",
            label: "Sync Alpha",
            group: "actions",
            perform: noop,
          },
          {
            id: "sync:beta",
            label: "Sync Alpha Two",
            group: "actions",
            perform: noop,
          },
          {
            id: "sync:submenu",
            label: "Sync Zeta Submenu",
            group: "actions",
            children: [
              { id: "sync:subchild", label: "Sub Child", perform: noop },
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

    await triggerKeyEvent(".command-center__input", "keydown", "Escape");
    await fillIn(".command-center__input", "ele");
    assert
      .dom('[data-command-id="async:elena"]')
      .exists("renders initial async result before refinement");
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

  test("locks group order on navigation or pointermove and appends slow async providers below fast results", async function (assert) {
    let resolveDelayedAsync;

    registerCommandCenterProvider({
      id: "sync-order-test",
      modes: ["default"],
      getItems: (query) =>
        query.trim() === "helena"
          ? [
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
            ]
          : [],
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

    registerCommandCenterProvider({
      id: "fast-entity-test",
      async: true,
      priority: 10,
      slow: false,
      modes: ["default"],
      getItems: (query) =>
        Promise.resolve(
          query.trim() === "zzprobe"
            ? [
                {
                  id: "fast:item",
                  label: "zzprobe",
                  group: "users",
                  url: "/u/zzprobe",
                },
              ]
            : []
        ),
    });

    registerCommandCenterProvider({
      id: "slow-contextual-test",
      async: true,
      priority: 20,
      slow: true,
      modes: ["default"],
      async getItems(query) {
        if (query.trim() !== "zzprobe") {
          return [];
        }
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
    await fillIn(".command-center__input", "helena");

    await triggerKeyEvent(".command-center__input", "keydown", "ArrowDown");
    assert
      .dom('[data-command-id="sync:nav-2"]')
      .hasClass("is-selected", "highlights second sync item on ArrowDown");

    const navGroupEl = find('[data-group="navigation"]');
    const navItemEl = find('[data-command-id="sync:nav-2"]');

    resolveDelayedAsync();
    await settled();

    assert.strictEqual(
      find('[data-group="navigation"]'),
      navGroupEl,
      "preserves existing group DOM node when async results arrive"
    );
    assert.strictEqual(
      find('[data-command-id="sync:nav-2"]'),
      navItemEl,
      "preserves existing item DOM node when async results arrive"
    );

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

    await triggerEvent(".command-center__results", "pointermove", {
      clientX: 10,
      clientY: 10,
    });
    await triggerEvent(".command-center__results", "pointermove", {
      clientX: 25,
      clientY: 25,
    });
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

    await fillIn(".command-center__input", "zzprobe");
    await waitUntil(() => find('[data-command-id="slow:contextual"]'));

    const slowProbeGroups = findAll(".command-center__group").map(
      (element) => element.dataset.group
    );
    assert.true(slowProbeGroups.includes("users"), "renders fast async group");
    assert.true(
      slowProbeGroups.includes("contextual"),
      "renders slow async group"
    );
    assert.true(
      slowProbeGroups.indexOf("users") < slowProbeGroups.indexOf("contextual"),
      "appends slow provider below already-rendered fast group despite higher normal priority"
    );
  });

  test("keeps lowPriority slow groups below later standard slow groups unless locked by user interaction", async function (assert) {
    let resolveTopics;

    pretender.get("/tags/filter/search", () => response({ results: [] }));
    pretender.get("/search/query", () =>
      response({ posts: [], topics: [], users: [], groups: [], tags: [] })
    );

    registerCommandCenterProvider({
      id: "low-slow-provider",
      async: true,
      priority: 40,
      slow: true,
      modes: ["default"],
      getItems(query) {
        if (query.trim() !== "zzlowprio") {
          return Promise.resolve([]);
        }
        return Promise.resolve([
          {
            id: "low:1",
            label: "zzlowprio message",
            group: "low-results",
            groupLabel: "Low results",
            lowPriority: true,
            url: "/low/1",
          },
          {
            id: "search:low:zzlowprio",
            label: 'Search low for "zzlowprio"',
            group: "search",
            url: "/search?q=zzlowprio",
          },
        ]);
      },
    });

    registerCommandCenterProvider({
      id: "topics-slow-provider",
      async: true,
      priority: 50,
      slow: true,
      modes: ["default"],
      getItems(query) {
        if (query.trim() !== "zzlowprio") {
          return Promise.resolve([]);
        }
        return new Promise((resolve) => {
          resolveTopics = () =>
            resolve([
              {
                id: "topic:1",
                label: "Release checklist",
                group: "topics",
                url: "/t/release-checklist/1",
              },
            ]);
        });
      },
    });

    const groupKeys = () =>
      findAll(".command-center__group").map((element) => element.dataset.group);

    await render(<template><CommandCenter /></template>);
    await fillIn(".command-center__input", "zzlowprio");
    await waitUntil(() => find('[data-command-id="low:1"]'));

    assert.deepEqual(
      groupKeys(),
      ["low-results", "search"],
      "renders lowPriority results ahead of search while topics are pending"
    );

    resolveTopics();
    await waitUntil(() => find('[data-command-id="topic:1"]'));

    assert.deepEqual(
      groupKeys(),
      ["topics", "low-results", "search"],
      "places later-arriving topics ahead of unlocked lowPriority results and keeps search last"
    );

    resolveTopics = null;
    await fillIn(".command-center__input", "");
    await fillIn(".command-center__input", "zzlowprio");
    await waitUntil(() => find('[data-command-id="low:1"]'));

    await triggerKeyEvent(".command-center__input", "keydown", "ArrowDown");

    resolveTopics();
    await waitUntil(() => find('[data-command-id="topic:1"]'));

    assert.deepEqual(
      groupKeys(),
      ["low-results", "topics", "search"],
      "keeps lowPriority group locked in place after user navigation while search stays last"
    );
  });

  // parity: search.no-results (admin results render like any other)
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
    input.dispatchEvent(
      new KeyboardEvent("keydown", {
        key: "Enter",
        keyCode: 229,
        bubbles: true,
      })
    );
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

  test("renders icon, image, text, emoji, and category square swatch prefixes with badges", async function (assert) {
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

    registerCommandCenterProvider({
      id: "prefix-rendering",
      modes: ["default"],
      getItems() {
        return [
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
        ];
      },
    });

    await render(<template><CommandCenter /></template>);
    await fillIn(".command-center__input", "Item");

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

    await fillIn(".command-center__input", "#");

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

  test("renders topic category, tags, and title emojis", async function (assert) {
    this.siteSettings.tagging_enabled = true;
    this.siteSettings.enable_emoji = true;
    this.siteSettings.enable_inline_emoji_translation = true;

    registerCommandCenterProvider({
      id: "topic-meta-and-emojis",
      modes: ["default"],
      getItems() {
        return [
          {
            id: "topic:101",
            label: "Launch :rocket: update",
            group: "topics",
            modes: ["default"],
            url: "/t/launch-rocket/101",
            topic: {
              category: {
                id: 7,
                name: "dev",
                slug: "dev",
                color: "0088CC",
                style_type: "square",
              },
              tags: [
                { id: 1, name: "release", slug: "release" },
                { id: 2, name: "beta", slug: "beta" },
              ],
            },
          },
          {
            id: "topic:102",
            label: "Private 🎉 note",
            group: "topics",
            modes: ["default"],
            url: "/t/private-note/102",
            topic: { category: null, tags: [] },
          },
          {
            id: "topic:103",
            label: "<script>alert(1)</script> :+1: guide",
            group: "topics",
            modes: ["default"],
            url: "/t/xss-guide/103",
            topic: { category: null, tags: [] },
          },
          {
            id: "topic:104",
            label: "Launch 🎉:rocket: update",
            group: "topics",
            modes: ["default"],
            url: "/t/launch-adjacent-emoji/104",
            topic: { category: null, tags: [] },
          },
        ];
      },
    });

    await render(<template><CommandCenter /></template>);

    await fillIn(".command-center__input", "launch");
    assert
      .dom(
        '[data-command-id="topic:101"] .command-center__item-label img.emoji[alt="rocket"]'
      )
      .exists("renders emoji image inside item label");
    assert
      .dom(
        '[data-command-id="topic:101"] .command-center__item-label mark.command-center__highlight'
      )
      .hasText("Launch", "preserves fuzzy match highlight alongside emoji");
    assert
      .dom(
        '[data-command-id="topic:101"] .command-center__item-topic-meta span.badge-category__wrapper'
      )
      .hasText("dev", "renders non-link category badge below topic title");
    assert
      .dom('[data-command-id="topic:101"] .command-center__item-topic-meta a')
      .doesNotExist("avoids nested anchor elements inside command center row");
    assert
      .dom(
        '[data-command-id="topic:101"] .command-center__item-topic-meta .discourse-tags span.discourse-tag'
      )
      .exists({ count: 2 }, "renders non-link tags below topic title");

    await fillIn(".command-center__input", "rock");
    assert
      .dom(
        '[data-command-id="topic:101"] .command-center__item-label mark.command-center__highlight img.emoji[alt="rocket"]'
      )
      .exists(
        "keeps shortcode emoji intact and highlighted when query matches inside shortcode"
      );

    await fillIn(".command-center__input", "rocket");
    assert
      .dom(
        '[data-command-id="topic:104"] .command-center__item-label img.emoji[alt="tada"]'
      )
      .exists("renders adjacent Unicode emoji alongside shortcode emoji");
    assert
      .dom(
        '[data-command-id="topic:104"] .command-center__item-label mark.command-center__highlight img.emoji[alt="tada"]'
      )
      .doesNotExist(
        "does not highlight adjacent Unicode emoji when only neighboring shortcode matched"
      );
    assert
      .dom(
        '[data-command-id="topic:104"] .command-center__item-label mark.command-center__highlight img.emoji[alt="rocket"]'
      )
      .exists(
        "highlights only the matching shortcode emoji in adjacent emoji sequence"
      );

    await fillIn(".command-center__input", "private");
    assert
      .dom(
        '[data-command-id="topic:102"] .command-center__item-label img.emoji'
      )
      .exists("renders Unicode emoji in topic title");
    assert
      .dom('[data-command-id="topic:102"] .command-center__item-topic-meta')
      .doesNotExist(
        "omits topic metadata wrapper when category and tags are empty"
      );

    await fillIn(".command-center__input", "script");
    assert
      .dom('[data-command-id="topic:103"] script')
      .doesNotExist(
        "does not inject unescaped script tag when emoji is present"
      );
    assert
      .dom(
        '[data-command-id="topic:103"] .command-center__item-label mark.command-center__highlight'
      )
      .hasText(
        "script",
        "highlights escaped query match when emoji is present"
      );
    assert
      .dom(
        '[data-command-id="topic:103"] .command-center__item-label img.emoji'
      )
      .exists("renders shortcode emoji alongside escaped HTML content");

    this.siteSettings.tagging_enabled = false;
    await render(<template><CommandCenter /></template>);
    await fillIn(".command-center__input", "launch");
    assert
      .dom(
        '[data-command-id="topic:101"] .command-center__item-topic-meta span.badge-category__wrapper'
      )
      .hasText("dev", "keeps category badge when tagging is disabled");
    assert
      .dom(
        '[data-command-id="topic:101"] .command-center__item-topic-meta .discourse-tags'
      )
      .doesNotExist("hides topic tags when tagging_enabled is false");
  });

  test("only updates selection on actual pointer movement, ignoring stationary or synthetic pointer events", async function (assert) {
    registerCommandCenterProvider({
      id: "pointer-selection-test",
      modes: ["default"],
      getItems(query) {
        if (query.trim() !== "pointer") {
          return [];
        }

        return [
          {
            id: "pointer:first",
            label: "Pointer item A",
            group: "actions",
            url: "/pointer-first",
          },
          {
            id: "pointer:second",
            label: "Pointer item B",
            group: "actions",
            perform: () => {},
          },
          {
            id: "pointer:third",
            label: "Pointer item C",
            group: "actions",
            url: "/pointer-third",
          },
        ];
      },
    });

    await render(<template><CommandCenter /></template>);
    await fillIn(".command-center__input", "pointer");

    assert
      .dom('[data-command-id="pointer:first"]')
      .hasClass("is-selected", "selects first item initially");

    await triggerEvent('[data-command-id="pointer:second"]', "mouseenter");
    await triggerEvent(".command-center", "pointerenter", {
      clientX: 100,
      clientY: 100,
    });
    await triggerEvent('[data-command-id="pointer:second"]', "pointermove", {
      clientX: 100,
      clientY: 100,
    });
    await triggerEvent('[data-command-id="pointer:second"]', "pointermove", {
      clientX: 100.4,
      clientY: 100.4,
    });

    assert
      .dom('[data-command-id="pointer:first"]')
      .hasClass(
        "is-selected",
        "keeps initial selection when pointer has not moved"
      );
    assert
      .dom('[data-command-id="pointer:second"]')
      .doesNotHaveClass(
        "is-selected",
        "does not select item under stationary cursor"
      );

    await triggerEvent('[data-command-id="pointer:second"]', "pointermove", {
      clientX: 120,
      clientY: 140,
    });
    assert
      .dom('[data-command-id="pointer:second"]')
      .hasClass(
        "is-selected",
        "selects button item once pointer moves to new coordinates"
      );

    await triggerKeyEvent(".command-center__input", "keydown", "ArrowDown");
    assert
      .dom('[data-command-id="pointer:third"]')
      .hasClass("is-selected", "moves selection down with keyboard");

    await triggerEvent('[data-command-id="pointer:second"]', "pointermove", {
      clientX: 120,
      clientY: 140,
    });
    assert
      .dom('[data-command-id="pointer:third"]')
      .hasClass(
        "is-selected",
        "ignores stationary synthetic pointermove after ArrowDown"
      );

    await triggerEvent('[data-command-id="pointer:second"]', "pointermove", {
      clientX: 125,
      clientY: 140,
    });
    assert
      .dom('[data-command-id="pointer:second"]')
      .hasClass(
        "is-selected",
        "re-selects item under cursor when pointer actually moves within it"
      );

    await triggerEvent('[data-command-id="pointer:third"]', "pointermove", {
      pointerType: "touch",
      clientX: 200,
      clientY: 220,
    });
    assert
      .dom('[data-command-id="pointer:second"]')
      .hasClass(
        "is-selected",
        "ignores touch pointermove when tracking pointer hover"
      );

    await triggerEvent(".command-center", "pointerleave");
    await triggerEvent('[data-command-id="pointer:third"]', "pointermove", {
      clientX: 300,
      clientY: 320,
    });
    assert
      .dom('[data-command-id="pointer:second"]')
      .hasClass(
        "is-selected",
        "treats first pointermove after pointerleave as seed without changing selection"
      );

    await triggerEvent('[data-command-id="pointer:third"]', "pointermove", {
      clientX: 310,
      clientY: 320,
    });
    assert
      .dom('[data-command-id="pointer:third"]')
      .hasClass(
        "is-selected",
        "selects link item when pointer moves after re-entry"
      );
  });

  test("supports dynamic getChildren submenus, ArrowRight/ArrowLeft navigation on empty query, and badges", async function (assert) {
    registerCommandCenterProvider({
      id: "submenu-and-badges",
      modes: ["default"],
      getItems: () => [
        {
          id: "ctx:inbox",
          label: "Inbox",
          url: "/my/messages",
          group: "contextual",
          badgeCount: 150,
          badgeHighlight: true,
        },
        {
          id: "action:pick-channel",
          label: "Search channel",
          group: "contextual",
          submenuPlaceholder: "Type to filter channels…",
          getChildren: async () => {
            await Promise.resolve();
            return [
              { id: "ch:general", label: "General", perform: () => {} },
              { id: "ch:random", label: "Random", perform: () => {} },
            ];
          },
        },
      ],
    });

    await render(<template><CommandCenter /></template>);

    assert
      .dom('[data-command-id="ctx:inbox"] .command-center__item-badge-count')
      .hasText("99+", "caps badge count above 99 at 99+");
    assert
      .dom('[data-command-id="ctx:inbox"] .command-center__item-badge-count')
      .hasClass("--highlight", "renders highlight modifier for urgent badges");

    await triggerKeyEvent(".command-center__input", "keydown", "ArrowDown");
    await triggerKeyEvent(".command-center__input", "keydown", "ArrowRight");

    await waitUntil(() => find('[data-command-id="ch:general"]'));
    assert
      .dom(".command-center__scope-back")
      .exists(
        "drills into getChildren submenu via ArrowRight when query empty"
      );
    assert
      .dom(".command-center__input")
      .hasAttribute(
        "placeholder",
        "Type to filter channels…",
        "applies submenuPlaceholder when entering submenu"
      );

    await fillIn(".command-center__input", "rand");
    await waitUntil(() => !find('[data-command-id="ch:general"]'));
    assert
      .dom('[data-command-id="ch:random"]')
      .exists("filters async getChildren items by typed query");

    await triggerKeyEvent(".command-center__input", "keydown", "ArrowLeft");
    assert
      .dom(".command-center__scope-back")
      .exists("does not pop submenu with ArrowLeft while query is non-empty");

    await fillIn(".command-center__input", "");
    await triggerKeyEvent(".command-center__input", "keydown", "ArrowLeft");
    assert
      .dom(".command-center__scope-back")
      .doesNotExist("pops back out of submenu via ArrowLeft on empty query");
  });

  test("clears stale async submenu results synchronously when input changes before debounce", async function (assert) {
    const publicSpy = sinon.spy();
    const staffSpy = sinon.spy();
    let resolveStaff;

    registerCommandCenterProvider({
      id: "stale-submenu-debounce",
      modes: ["default"],
      getItems: () => [
        {
          id: "topic:move-test",
          label: "Move to category",
          group: "contextual",
          getChildren: async (query) => {
            if (!query.trim()) {
              return [
                { id: "cat:public", label: "Public", perform: publicSpy },
              ];
            }
            await new Promise((resolve) => {
              resolveStaff = resolve;
            });
            return [{ id: "cat:staff", label: "Staff", perform: staffSpy }];
          },
        },
      ],
    });

    await render(<template><CommandCenter /></template>);
    await click('[data-command-id="topic:move-test"]');
    await waitUntil(() => find('[data-command-id="cat:public"]'));

    const input = find(".command-center__input");
    input.value = "staff";
    input.dispatchEvent(new Event("input", { bubbles: true }));
    input.dispatchEvent(
      new KeyboardEvent("keydown", {
        key: "Enter",
        bubbles: true,
        cancelable: true,
      })
    );

    assert.true(
      publicSpy.notCalled,
      "does not execute stale index-0 submenu result during debounce"
    );

    await waitUntil(() => !find('[data-command-id="cat:public"]'));

    await waitUntil(() => Boolean(resolveStaff));
    resolveStaff();
    await waitUntil(() => find('[data-command-id="cat:staff"]'));
    await triggerKeyEvent(".command-center__input", "keydown", "Enter");
    assert.true(
      staffSpy.calledOnce,
      "executes refreshed result once debounced submenu search resolves"
    );
  });

  test("renders close button when @closeModal is provided", async function (assert) {
    await render(<template><CommandCenter /></template>);

    assert
      .dom(".command-center__close")
      .doesNotExist("omits close button when @closeModal is not provided");

    const closeSpy = sinon.spy();
    await render(
      <template><CommandCenter @closeModal={{closeSpy}} /></template>
    );

    assert
      .dom(".command-center__close")
      .hasText(i18n("cancel"), "renders Cancel button when @closeModal exists");

    await click(".command-center__close");
    assert.true(
      closeSpy.calledOnce,
      "invokes @closeModal when Cancel button is clicked"
    );
  });

  test("omits highlights on search group rows and supports inline panels", async function (assert) {
    const FakePanel = <template>
      <div class="test-inline-panel" data-submit-count={{@submitCount}}>
        {{@query}}
      </div>
    </template>;

    registerCommandCenterProvider({
      id: "panel-test-provider",
      modes: ["default"],
      getItems(query) {
        if (!query.trim()) {
          return [];
        }

        return [
          {
            id: "test:search-panel",
            label: `Explore "${query.trim()}"`,
            group: "search",
            modes: ["default"],
            keywords: [query.trim()],
            panel: {
              component: FakePanel,
              label: "Explore",
              query: query.trim(),
            },
          },
        ];
      },
    });

    await render(<template><CommandCenter /></template>);
    await fillIn(".command-center__input", "thumbnails");

    assert
      .dom('[data-command-id="test:search-panel"] .command-center__item-arrow')
      .exists("renders drilldown arrow on inline panel item");
    assert
      .dom(
        '[data-command-id="test:search-panel"] mark.command-center__highlight'
      )
      .doesNotExist("does not highlight echoed query in search group rows");

    await click('[data-command-id="test:search-panel"]');
    assert
      .dom(".command-center__panel .test-inline-panel")
      .hasText("thumbnails", "opens inline panel with the current query")
      .hasAttribute("data-submit-count", "0");
    assert
      .dom(".command-center__scope-label")
      .hasText("Explore", "shows panel label in header pill");

    await fillIn(".command-center__input", "backups");
    await triggerKeyEvent(".command-center__input", "keydown", "Enter");
    assert
      .dom(".command-center__panel .test-inline-panel")
      .hasText("backups", "updates panel query on Enter")
      .hasAttribute("data-submit-count", "1");

    await triggerKeyEvent(".command-center__input", "keydown", "Escape");
    assert
      .dom(".command-center__panel")
      .doesNotExist("closes inline panel on Escape");
    assert
      .dom(".command-center__input")
      .hasValue("thumbnails", "restores previous query when leaving panel");
    assert
      .dom('[data-command-id="test:search-panel"]')
      .exists("restores Command Center results when leaving panel");

    await click('[data-command-id="test:search-panel"]');
    assert.dom(".command-center__panel").exists("reopens inline panel cleanly");

    await click(".command-center__scope-back");
    assert
      .dom(".command-center__panel")
      .doesNotExist("closes inline panel via back button");
    assert
      .dom(".command-center__input")
      .hasValue("thumbnails", "restores previous query on back button");
  });
});

module("Integration | Component | CommandCenter | anonymous", function (hooks) {
  setupRenderingTest(hooks, { anonymous: true });

  test("renders sign-up and login CTAs based on site settings", async function (assert) {
    this.siteSettings.allow_new_registrations = true;
    this.siteSettings.invite_only = false;
    this.siteSettings.enable_discourse_connect = false;

    const closeSpy = sinon.spy();
    const applicationRoute = this.owner.lookup("route:application");
    const sendStub = sinon.stub(applicationRoute, "send");

    await render(
      <template><CommandCenter @closeModal={{closeSpy}} /></template>
    );

    assert
      .dom(".command-center__anon-cta-text")
      .hasText(
        i18n("command_center.anon_signup_cta"),
        "shows sign-up recommendation message for open registration"
      );
    assert
      .dom(".command-center__anon-signup")
      .exists("renders Sign up button when registration is open");
    assert
      .dom(".command-center__anon-login")
      .exists("renders Log in button alongside Sign up");

    await click(".command-center__anon-signup");
    assert.true(closeSpy.calledOnce, "closes Command Center before sign-up");
    assert.true(
      sendStub.calledOnceWithExactly("showCreateAccount"),
      "triggers showCreateAccount on application route"
    );

    this.siteSettings.invite_only = true;
    await render(
      <template><CommandCenter @closeModal={{closeSpy}} /></template>
    );

    assert
      .dom(".command-center__anon-cta-text")
      .hasText(
        i18n("command_center.anon_login_cta"),
        "shows login recommendation when sign-ups are closed"
      );
    assert
      .dom(".command-center__anon-signup")
      .doesNotExist("hides Sign up button when invite_only is true");
    assert
      .dom(".command-center__anon-login")
      .exists("renders Log in button when sign-ups are closed");

    await click(".command-center__anon-login");
    assert.true(
      sendStub.calledWithExactly("showLogin"),
      "triggers showLogin on application route"
    );

    this.owner.lookup("service:site").set("isReadOnly", true);
    await render(<template><CommandCenter /></template>);
    assert
      .dom(".command-center__anon-cta")
      .doesNotExist("hides CTA in read-only mode");
  });
});
