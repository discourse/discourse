import { set } from "@ember/object";
import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import SlowModeNotice from "discourse/components/slow-mode-notice";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | SlowModeNotice", function (hooks) {
  setupRenderingTest(hooks);

  test("only renders when slow mode is active with a notice or group restriction", async function (assert) {
    this.topic = {
      slow_mode_seconds: 3600,
      closed: false,
      slow_mode_allowed_groups: [],
      slow_mode_notice: null,
      slow_mode_restricted: false,
    };

    await render(<template><SlowModeNotice @topic={{this.topic}} /></template>);

    assert
      .dom(".slow-mode-notice")
      .doesNotExist("hides banner without notice or group restriction");

    set(this.topic, "slow_mode_notice", "<p>Take a breather.</p>");
    await settled();

    assert.dom(".slow-mode-notice").exists("shows banner when notice is set");
    assert.dom(".slow-mode-notice__message").hasText("Take a breather.");
    assert
      .dom(".slow-mode-notice__facts")
      .includesText("One post every hour")
      .includesText("Until turned off");

    set(this.topic, "closed", true);
    await settled();

    assert.dom(".slow-mode-notice").doesNotExist("hides banner when closed");
  });

  test("renders restricted groups chip and staff-only edit button", async function (assert) {
    let editOpened = false;
    this.openEdit = () => {
      editOpened = true;
    };
    this.topic = {
      slow_mode_seconds: 600,
      closed: false,
      slow_mode_allowed_groups: [
        { id: 12, name: "trust_level_2" },
        { id: 42, name: "style_guide_committee" },
      ],
      slow_mode_notice: null,
      slow_mode_enabled_until: "2026-12-20T08:00:00Z",
    };
    this.user = { canManageTopic: false };

    await render(
      <template>
        <SlowModeNotice
          @showTopicSlowModeUpdate={{this.openEdit}}
          @topic={{this.topic}}
          @user={{this.user}}
        />
      </template>
    );

    assert
      .dom(".slow-mode-notice__fact.--restricted")
      .hasText("Members of trust_level_2 or style_guide_committee can reply");
    assert
      .dom(".slow-mode-notice__facts")
      .includesText("One post every 10 minutes");
    assert.dom(".slow-mode-notice__edit").doesNotExist("hidden for members");
    assert.dom(".d-icon-lock").doesNotExist("does not use lock icon");

    set(this, "user", { canManageTopic: true });
    await settled();

    assert.dom(".slow-mode-notice__edit").exists("visible for staff");
    await click(".slow-mode-notice__edit");
    assert.true(editOpened, "triggers edit modal action");
  });
});
