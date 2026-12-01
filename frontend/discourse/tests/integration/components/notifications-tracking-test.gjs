import { hash } from "@ember/helper";
import { on } from "@ember/modifier";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import NotificationsTracking from "discourse/components/notifications-tracking";
import TopicNotificationsTracking from "discourse/components/topic-notifications-tracking";
import { forceMobile } from "discourse/lib/mobile";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { i18n } from "discourse-i18n";

function extractDescriptions(rows) {
  return [...rows].map((el) =>
    el
      .querySelector(".notifications-tracking-btn__description")
      .textContent.trim()
  );
}

function getTranslations(type = "") {
  return ["watching", "tracking", "regular", "muted"].map((key) => {
    return i18n(`topic.notifications.${key}${type}.description`);
  });
}

module("Integration | Component | TopicTracking", function (hooks) {
  setupRenderingTest(hooks);

  test("regular topic notification level descriptions", async function (assert) {
    await render(
      <template><TopicNotificationsTracking @levelId={{1}} /></template>
    );

    await click(".notifications-tracking-trigger");

    const uiTexts = extractDescriptions(
      document.querySelectorAll(".notifications-tracking-btn")
    );
    const descriptions = getTranslations();

    assert.strictEqual(
      uiTexts.length,
      descriptions.length,
      "has the correct copy"
    );

    uiTexts.forEach((text, index) => {
      assert.strictEqual(
        text.trim(),
        descriptions[index].trim(),
        "has the correct copy"
      );
    });
  });

  test("PM topic notification level descriptions", async function (assert) {
    await render(
      <template>
        <TopicNotificationsTracking
          @levelId={{1}}
          @topic={{hash archetype="private_message"}}
        />
      </template>
    );

    await click(".notifications-tracking-trigger");

    const uiTexts = extractDescriptions(
      document.querySelectorAll(".notifications-tracking-btn")
    );
    const descriptions = getTranslations("_pm");

    assert.strictEqual(
      uiTexts.length,
      descriptions.length,
      "has the correct copy"
    );

    uiTexts.forEach((text, index) => {
      assert.strictEqual(
        text.trim(),
        descriptions[index].trim(),
        "has the correct copy"
      );
    });
  });

  test("caret", async function (assert) {
    await render(<template><TopicNotificationsTracking /></template>);

    assert.dom(".notifications-tracking-btn__caret").exists();
  });
});

module("Integration | Component | TopicTracking - Mobile", function (hooks) {
  setupRenderingTest(hooks);

  test("no caret", async function (assert) {
    forceMobile();

    await render(<template><TopicNotificationsTracking /></template>);

    assert.dom(".notifications-tracking-btn__caret").doesNotExist();
  });
});

module("Integration | Component | NotificationsTracking", function (hooks) {
  setupRenderingTest(hooks);

  test("opens and picks inside a form without submitting it", async function (assert) {
    let submits = 0;
    const picked = [];
    const onSubmit = (event) => {
      event.preventDefault();
      submits++;
    };
    const onChange = (levelId) => picked.push(levelId);

    await render(
      <template>
        <form {{on "submit" onSubmit}}>
          <NotificationsTracking
            @levelId={{1}}
            @onChange={{onChange}}
            @prefix="groups.notifications"
          />
        </form>
      </template>
    );

    await click(".notifications-tracking-trigger");

    assert.dom(".notifications-tracking-content").exists("the menu opens");
    assert.strictEqual(submits, 0, "opening doesn't submit the form");

    await click(".notifications-tracking-content [data-level-id='2']");

    assert.deepEqual(picked, [2]);
    assert.strictEqual(submits, 0, "picking doesn't submit the form");
  });
});
