import { tracked } from "@glimmer/tracking";
import { render, rerender, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import TopicTimerInfo from "discourse/components/topic-timer-info";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | TopicTimerInfo", function (hooks) {
  setupRenderingTest(hooks);

  test("does not crash when category does not exist in client cache", async function (assert) {
    const executeAt = moment().add(2, "days").toISOString();

    await render(
      <template>
        <TopicTimerInfo
          @categoryId={{99999}}
          @executeAt={{executeAt}}
          @statusType="publish_to_category"
        />
      </template>
    );

    assert.dom(".topic-timer-heading").exists();
  });

  test("displays delete after last post notice when basedOnLastPost is true", async function (assert) {
    const executeAt = moment().add(2, "days").toISOString();

    await render(
      <template>
        <TopicTimerInfo
          @basedOnLastPost={{true}}
          @durationMinutes={{2880}}
          @executeAt={{executeAt}}
          @statusType="delete"
        />
      </template>
    );

    assert
      .dom(".topic-timer-heading")
      .matchesText(/will be deleted.*after the last reply/);
  });

  test("follows @executeAt changes", async function (assert) {
    const executeAt = tracked(moment().add(2, "days").toISOString());

    await render(
      <template>
        <TopicTimerInfo @executeAt={{executeAt.value}} @statusType="close" />
      </template>
    );
    assert.dom(".topic-timer-heading").exists("shows a future timer");

    executeAt.value = moment().subtract(1, "day").toISOString();
    await rerender();
    assert.dom(".topic-timer-heading").doesNotExist("hides a past timer");

    executeAt.value = moment().add(3, "days").toISOString();
    await rerender();
    assert.dom(".topic-timer-heading").exists("shows a new future timer");
  });

  test("hides the timer once the topic status it sets has been toggled", async function (assert) {
    const executeAt = moment().add(2, "days").toISOString();
    const topicClosed = tracked(false);
    const statusUpdate = tracked(undefined);

    await render(
      <template>
        <TopicTimerInfo
          @executeAt={{executeAt}}
          @statusType="close"
          @statusUpdate={{statusUpdate.value}}
          @topicClosed={{topicClosed.value}}
        />
      </template>
    );
    assert.dom(".topic-timer-heading").exists("shows the close timer");

    topicClosed.value = true;
    statusUpdate.value = { closed: true };
    await settled();
    assert
      .dom(".topic-timer-heading")
      .doesNotExist("hides it after the topic closes");
  });
});
