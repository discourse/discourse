import { set } from "@ember/object";
import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import SlowModeInfo from "discourse/components/slow-mode-info";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { fakeTime } from "discourse/tests/helpers/qunit-helpers";

module("Integration | Component | SlowModeInfo", function (hooks) {
  setupRenderingTest(hooks);

  test("doesn't render if the topic is closed", async function (assert) {
    this.topic = { slow_mode_seconds: 3600, closed: true };

    await render(<template><SlowModeInfo @topic={{this.topic}} /></template>);

    assert.dom(".slow-mode-heading").doesNotExist("doesn't render the notice");
  });

  test("doesn't render if the slow mode is disabled", async function (assert) {
    this.topic = { slow_mode_seconds: 0, closed: false };

    await render(<template><SlowModeInfo @topic={{this.topic}} /></template>);

    assert.dom(".slow-mode-heading").doesNotExist("doesn't render the notice");
  });

  test("renders if slow mode is enabled and hides once turned off", async function (assert) {
    const topic = { slow_mode_seconds: 3600, closed: false };
    this.topic = topic;

    await render(<template><SlowModeInfo @topic={{this.topic}} /></template>);

    assert
      .dom(".slow-mode-heading")
      .includesText("Slow mode: one post every hour", "renders interval text");

    set(topic, "slow_mode_seconds", 0);
    await settled();

    assert
      .dom(".slow-mode-heading")
      .doesNotExist("drops the notice when the topic is updated");
  });

  test("renders staff view with edit and remove actions and detail line", async function (assert) {
    let editClicked = false;
    this.editAction = () => {
      editClicked = true;
    };
    this.topic = {
      slow_mode_seconds: 3600,
      closed: false,
      slow_mode_allowed_groups: [{ id: 11, name: "trust_level_1" }],
      slow_mode_enabled_until: null,
    };
    this.user = { staff: true, canManageTopic: true };

    await render(
      <template>
        <SlowModeInfo
          @showTopicSlowModeUpdate={{this.editAction}}
          @topic={{this.topic}}
          @user={{this.user}}
        />
      </template>
    );

    assert
      .dom(".slow-mode-heading")
      .includesText("Slow mode: one post every hour");
    assert
      .dom(".slow-mode-heading__detail")
      .hasText(
        "Members of trust_level_1 can reply. On until turned off. Staff aren't affected."
      );
    assert.dom(".slow-mode-edit").exists("shows edit button");
    assert.dom(".slow-mode-remove").exists("shows remove button");

    await click(".slow-mode-edit");
    assert.true(editClicked, "edit button invokes callback");
  });

  test("renders member views for ready, cooldown, and restricted states", async function (assert) {
    const clock = fakeTime("2026-12-18T16:09:00Z", "UTC", true);
    try {
      this.user = { staff: false, canManageTopic: false, groups: [] };
      this.topic = {
        slow_mode_seconds: 3600,
        closed: false,
        user_last_posted_at: null,
        slow_mode_allowed_groups: [],
        slow_mode_restricted: false,
      };

      await render(
        <template>
          <SlowModeInfo @topic={{this.topic}} @user={{this.user}} />
        </template>
      );

      assert
        .dom(".slow-mode-heading")
        .includesText("Slow mode: one post every hour");
      assert.dom(".slow-mode-heading__detail").hasText("You can post now.");
      assert.dom(".slow-mode-remove").doesNotExist();

      set(this.topic, "user_last_posted_at", "2026-12-18T15:50:00Z");
      await settled();

      assert
        .dom(".slow-mode-heading")
        .includesText("You can post again in 41 minutes");
      assert
        .dom(".slow-mode-heading__detail")
        .hasText("Slow mode is on: one post every hour.");

      set(this.topic, "slow_mode_restricted", true);
      set(this.topic, "slow_mode_allowed_groups", [
        { id: 11, name: "trust_level_1" },
        { id: 42, name: "committee" },
      ]);
      await settled();

      assert
        .dom(".slow-mode-heading")
        .includesText(
          "Only members of trust_level_1 or committee can reply while slow mode is on"
        );
      assert
        .dom(".slow-mode-heading__detail")
        .hasText("You can still read, like and flag posts.");
      assert.dom(".d-icon-comment-slash").exists("uses comment-slash icon");
      assert.dom(".d-icon-lock").doesNotExist("does not use lock icon");
    } finally {
      clock.restore();
    }
  });
});
