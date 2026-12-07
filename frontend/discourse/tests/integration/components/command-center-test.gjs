import { fillIn, render, triggerKeyEvent } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import {
  registerCommandCenterAction,
  registerCommandCenterProvider,
} from "discourse/lib/command-center/registry";
import CommandCenter from "discourse/static/command-center/components/command-center";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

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
      modes: ["default"],
      getItems() {
        return [
          {
            id: "action:test-logout",
            label: "Log out",
            group: "actions",
            perform: () => {},
          },
          {
            id: "tag:monkey",
            label: "monkey",
            group: "tags",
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
});
