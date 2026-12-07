import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import CategoryNotificationsTracking from "discourse/components/category-notifications-tracking";
import NotificationsTracking from "discourse/components/notifications-tracking";
import TagNotificationsTracking from "discourse/components/tag-notifications-tracking";
import TopicNotificationsTracking from "discourse/components/topic-notifications-tracking";
import { forceMobile } from "discourse/lib/mobile";
import { withPluginApi } from "discourse/lib/plugin-api";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/d-select-helper";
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

module(
  "Integration | Component | NotificationsTracking - new select controls",
  function (hooks) {
    setupRenderingTest(hooks);

    const PICKER = ".notifications-tracking-trigger-btn";

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
    });

    test("shows the level and lists the topic's levels with their descriptions", async function (assert) {
      await render(
        <template><TopicNotificationsTracking @levelId={{2}} /></template>
      );

      assert.dom(PICKER).exists({ count: 1 });
      assert.dom(".topic-notifications-tracking").exists();
      assert
        .dSelect(PICKER)
        .hasLabel(i18n("topic.notifications.tracking.title"));
      assert.dom(`${PICKER} .d-icon-d-tracking`).exists();
      assert
        .dom(PICKER)
        .hasAttribute("data-level-name", "tracking")
        .hasAttribute("data-level-id", "2");

      await dSelect(PICKER).open();

      assert.deepEqual(
        [...document.querySelectorAll("[role='option']")].map(
          (row) => row.dataset.value
        ),
        ["3", "2", "1", "0"]
      );
      assert
        .dom("[role='option'][data-value='3']")
        .includesText(i18n("topic.notifications.watching.title"))
        .includesText(i18n("topic.notifications.watching.description"));
      assert.dom("[role='option'][data-value='3'] .d-icon-d-watching").exists();
      assert
        .dom("[role='option'][data-value='2']")
        .hasAttribute("aria-selected", "true");
    });

    test("describes a personal message's levels", async function (assert) {
      await render(
        <template>
          <TopicNotificationsTracking
            @levelId={{1}}
            @topic={{hash archetype="private_message"}}
          />
        </template>
      );
      await dSelect(PICKER).open();

      assert
        .dom("[role='option'][data-value='3']")
        .includesText(i18n("topic.notifications.watching_pm.description"));
    });

    test("descriptions go through the transformer", async function (assert) {
      const contexts = [];
      withPluginApi((api) =>
        api.registerValueTransformer(
          "notifications-tracking-description",
          ({ value, context }) => {
            contexts.push(context);
            return context.level.key === "tracking" ? "Solved only" : value;
          }
        )
      );
      const topic = { id: 4, archetype: "regular" };

      await render(
        <template>
          <TopicNotificationsTracking @levelId={{1}} @topic={{topic}} />
        </template>
      );
      await dSelect(PICKER).open();

      assert.dom("[role='option'][data-value='2']").includesText("Solved only");
      assert.strictEqual(contexts[0].topic, topic);
      assert.strictEqual(contexts[0].prefix, "topic.notifications");
    });

    test("lists every level unless given some", async function (assert) {
      await render(
        <template><CategoryNotificationsTracking @levelId={{4}} /></template>
      );

      assert
        .dSelect(PICKER)
        .hasLabel(i18n("category.notifications.watching_first_post.title"));

      await dSelect(PICKER).open();

      assert.dom("[role='option']").exists({ count: 5 });
    });

    test("hands back the picked level's id", async function (assert) {
      const picked = [];
      const onChange = (level) => picked.push(level);

      await render(
        <template>
          <TopicNotificationsTracking @levelId={{1}} @onChange={{onChange}} />
        </template>
      );
      await dSelect(PICKER).select(3);

      assert.deepEqual(picked, [3]);
    });

    test("an unset level shows as normal and can still be set to it", async function (assert) {
      const picked = [];
      const onChange = (level) => picked.push(level);

      await render(
        <template>
          <CategoryNotificationsTracking @onChange={{onChange}} />
        </template>
      );

      assert
        .dSelect(PICKER)
        .hasLabel(i18n("category.notifications.regular.title"));

      await dSelect(PICKER).select(1);

      assert.deepEqual(picked, [1]);
    });

    test("can show only the level's icon", async function (assert) {
      await render(
        <template><TagNotificationsTracking @levelId={{3}} /></template>
      );

      assert.dom(`${PICKER} .d-icon-d-watching`).exists();
      assert.dom(PICKER).hasNoText();
      assert
        .dom(`${PICKER} [role='combobox'], ${PICKER}[role='combobox']`)
        .hasAria(
          "label",
          `${i18n("select_notification_level.level")}, ${i18n("tagging.notifications.watching.title")}`
        );
      assert.dom(PICKER).hasAttribute(
        "title",
        i18n("notifications_tracking.tooltip", {
          level: i18n("tagging.notifications.watching.title"),
        })
      );
    });

    test("takes its name from a label on the page", async function (assert) {
      await render(
        <template>
          <span id="level-label">Default level</span>
          <NotificationsTracking
            @ariaLabelledBy="level-label"
            @levelId={{3}}
            @prefix="groups.notifications"
          />
        </template>
      );

      assert
        .dom(`${PICKER} [role='combobox'], ${PICKER}[role='combobox']`)
        .hasAria("labelledby", /level-label/);
    });

    test("hides the caret on mobile", async function (assert) {
      forceMobile();

      await render(
        <template><TopicNotificationsTracking @levelId={{1}} /></template>
      );

      assert.dom(PICKER).exists();
      assert.dom(`${PICKER} .d-select__caret`).doesNotExist();
    });
  }
);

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
