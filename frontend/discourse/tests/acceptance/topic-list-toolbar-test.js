import { focus, triggerKeyEvent, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const FILTERS = ".navigation-filters[role='toolbar']";
const ACTIONS = ".navigation-controls[role='toolbar']";

function filterItems() {
  return [
    ...document.querySelectorAll(
      `${FILTERS} .category-breadcrumb .select-kit-header, ${FILTERS} #navigation-bar > li > a`
    ),
  ];
}

function tabStops(selector) {
  return [
    ...document.querySelectorAll(
      `${selector} a, ${selector} button, ${selector} summary`
    ),
  ].filter((element) => element.tabIndex === 0);
}

acceptance("Topic list - filter and action toolbars", function (needs) {
  needs.user();

  test("the filters and the actions are each one named toolbar", async function (assert) {
    await visit("/latest");

    assert
      .dom(FILTERS)
      .hasAttribute("aria-label", i18n("discovery.list_filters"));
    assert
      .dom(ACTIONS)
      .hasAttribute("aria-label", i18n("discovery.list_actions"));
    assert.strictEqual(
      tabStops(FILTERS).length,
      1,
      "one Tab stop for the filters"
    );
    assert.strictEqual(
      tabStops(ACTIONS).length,
      1,
      "one Tab stop for the actions"
    );
  });

  test("Right and Left move between the filters, and stop at the ends", async function (assert) {
    await visit("/latest");

    const [first, second] = filterItems();
    const last = filterItems().at(-1);

    await focus(first);
    await triggerKeyEvent(first, "keydown", "ArrowLeft");
    assert.dom(first).isFocused("Left on the first filter stays put");

    await triggerKeyEvent(first, "keydown", "ArrowRight");
    assert.dom(second).isFocused("Right moves to the next filter");

    await triggerKeyEvent(second, "keydown", "End");
    assert.dom(last).isFocused("End goes to the last filter");

    await triggerKeyEvent(last, "keydown", "ArrowRight");
    assert.dom(last).isFocused("Right on the last filter stays put");
  });
});
