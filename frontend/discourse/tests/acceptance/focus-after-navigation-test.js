import {
  click,
  currentURL,
  focus,
  settled,
  triggerKeyEvent,
  visit,
} from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import NotificationFixtures from "discourse/tests/fixtures/notification-fixtures";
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

acceptance("Focus when going back", function (needs) {
  needs.user();

  needs.pretender((server, helper) => {
    server.get("/notifications", () =>
      helper.response(cloneJSON(NotificationFixtures["/notifications"]))
    );
  });

  const NOTIFICATIONS = "/u/eviltrout/notifications";
  const NOTIFICATION = ".notification.liked-consolidated a";

  // Tests have no browser history, so going back is a visit to the page that was
  // left, with the history store reporting a back navigation.
  async function goBack(owner) {
    const historyStore = owner.lookup("service:history-store");
    Object.defineProperty(historyStore, "isPoppedState", {
      configurable: true,
      get: () => true,
    });
    await visit(NOTIFICATIONS);
  }

  test("a keyboard user going back lands on the notification they opened", async function (assert) {
    await visit(NOTIFICATIONS);
    const href = document.querySelector(NOTIFICATION).getAttribute("href");

    await focus(NOTIFICATION);
    await triggerKeyEvent(document, "keydown", "Enter");
    document.querySelector(NOTIFICATION).click();
    await settled();
    assert.strictEqual(currentURL(), href, "the notification was opened");

    await goBack(this.owner);

    assert
      .dom(`#main-outlet a[href="${href}"]`)
      .isFocused("focus is on the notification that was opened");
  });

  test("a mouse user going back is not moved to the notification", async function (assert) {
    await visit(NOTIFICATIONS);
    const href = document.querySelector(NOTIFICATION).getAttribute("href");

    await click(NOTIFICATION);
    assert.strictEqual(currentURL(), href, "the notification was opened");
    assert.strictEqual(
      this.owner.lookup("service:history-store").get("lastHref"),
      undefined,
      "a click stores no link to return to"
    );

    await goBack(this.owner);

    assert
      .dom(`#main-outlet a[href="${href}"]`)
      .isNotFocused("focus is not moved to the notification");
  });
});
