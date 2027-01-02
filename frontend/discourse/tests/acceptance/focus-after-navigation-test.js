import {
  click,
  currentURL,
  focus,
  settled,
  triggerKeyEvent,
  visit,
} from "@ember/test-helpers";
import { test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const LATEST_LINK = "#navigation-bar a[href='/latest']";
const FIRST_TOPIC = ".topic-list-item";

acceptance("Focus after moving to a list", function (needs) {
  needs.user();

  test("a keyboard user lands on the first topic of the list they moved to", async function (assert) {
    await visit("/categories");

    // Enter on a link: a key press, then the click it causes.
    await triggerKeyEvent(document, "keydown", "Enter");
    document.querySelector(LATEST_LINK).click();
    await settled();

    assert.strictEqual(currentURL(), "/latest");
    assert.strictEqual(
      document.activeElement,
      document.querySelector(FIRST_TOPIC),
      "focus is on the first topic's row"
    );
    assert
      .dom(FIRST_TOPIC)
      .hasClass("selected", "the row is selected, as j would leave it");
  });

  test("a mouse user's focus is not moved", async function (assert) {
    await visit("/categories");
    await click(LATEST_LINK);

    assert.strictEqual(currentURL(), "/latest");
    assert.notStrictEqual(
      document.activeElement,
      document.querySelector(FIRST_TOPIC),
      "focus is not moved to the first topic"
    );
  });

  test("on an empty list, focus stays on the filter that was chosen", async function (assert) {
    pretender.get("/new.json", () =>
      response({ users: [], topic_list: { topics: [], per_page: 30 } })
    );
    await visit("/latest");

    // Focus New first, as a keyboard user would reach it.
    await focus("#navigation-bar a[href='/new']");
    await triggerKeyEvent(document, "keydown", "Enter");
    document.querySelector("#navigation-bar a[href='/new']").click();
    await settled();

    assert.strictEqual(currentURL(), "/new");
    assert
      .dom("#navigation-bar a[href='/new']")
      .isFocused("focus is on New, now the current filter");
  });

  test("opening a topic by keyboard does not send focus to its suggested topics", async function (assert) {
    await visit("/latest");

    await triggerKeyEvent(document, "keydown", "Enter");
    await visit("/t/internationalization-localization/280");

    const inSuggested = document.activeElement.closest(
      "#suggested-topics, .more-topics__container"
    );
    assert.strictEqual(
      inSuggested,
      null,
      "focus is not in the suggested topics"
    );
  });

  test("a list page opened fresh starts on its first topic", async function (assert) {
    await visit("/latest");

    assert.strictEqual(
      document.activeElement,
      document.querySelector(FIRST_TOPIC),
      "focus is on the first topic's row"
    );
    assert.dom(FIRST_TOPIC).hasClass("selected", "the row is selected");
  });
});
