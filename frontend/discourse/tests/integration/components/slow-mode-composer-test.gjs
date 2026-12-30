import { set, setProperties } from "@ember/object";
import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import ComposerMessages from "discourse/components/composer-messages";
import ComposerSaveButton from "discourse/components/composer-save-button";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { fakeTime } from "discourse/tests/helpers/qunit-helpers";

module("Integration | Component | SlowModeComposer", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner
      .lookup("service:key-value-store")
      .remove("slow_mode_popup_dismissed");
  });

  test("ComposerMessages shows slow mode popup, persists ready dismissal until notice changes, and always shows wait/blocked", async function (assert) {
    const clock = fakeTime("2026-12-18T16:09:00Z", "UTC", true);
    try {
      const currentUser = this.owner.lookup("service:current-user");
      set(currentUser, "admin", false);
      set(currentUser, "moderator", false);

      const topic = {
        id: 34,
        slow_mode_seconds: 3600,
        closed: false,
        slow_mode_allowed_groups: [{ id: 11, name: "trust_level_1" }],
        slow_mode_restricted: false,
        slow_mode_notice: "<p>Keep it civil.</p>",
        user_last_posted_at: null,
      };

      this.composer = {
        viewOpenOrFullscreen: true,
        replyingToTopic: true,
        action: "reply",
        topic,
        store: this.owner.lookup("service:store"),
      };
      this.show = true;

      await render(
        <template>
          {{#if this.show}}
            <ComposerMessages @composer={{this.composer}} />
          {{/if}}
        </template>
      );

      assert
        .dom(".composer-popup.slow-mode-composer-message")
        .exists("shows popup in ready state")
        .includesText("You can post now.")
        .includesText("Keep it civil.");

      await click(".composer-popup .close");
      assert
        .dom(".composer-popup.slow-mode-composer-message")
        .doesNotExist("dismisses popup");

      // Re-mount: suppressed because same notice was dismissed while ready
      set(this, "show", false);
      await settled();
      set(this, "show", true);
      await settled();

      assert
        .dom(".composer-popup.slow-mode-composer-message")
        .doesNotExist("stays dismissed for same topic and notice");

      // Notice changes -> shows again
      topic.slow_mode_notice = "<p>Updated guidelines.</p>";
      set(this, "show", false);
      await settled();
      set(this, "show", true);
      await settled();

      assert
        .dom(".composer-popup.slow-mode-composer-message")
        .exists("re-appears when notice changes")
        .includesText("Updated guidelines.");
      await click(".composer-popup .close");

      // Cooldown always shows on open even after prior dismissal
      topic.user_last_posted_at = "2026-12-18T15:50:00Z";
      set(this, "show", false);
      await settled();
      set(this, "show", true);
      await settled();

      assert
        .dom(".composer-popup.slow-mode-composer-message")
        .exists("always shows during cooldown")
        .includesText("Keep writing, your draft is saved.");

      // Restricted always shows on open
      topic.slow_mode_restricted = true;
      set(this, "show", false);
      await settled();
      set(this, "show", true);
      await settled();

      assert
        .dom(".composer-popup.slow-mode-composer-message")
        .exists("always shows when restricted")
        .includesText("Only members of trust_level_1 can reply right now.");

      // Live topic:reloaded updates: restricted -> cooldown -> off -> enabled again
      const appEvents = this.owner.lookup("service:app-events");
      setProperties(topic, {
        slow_mode_restricted: false,
        user_last_posted_at: "2026-12-18T15:55:00Z",
        slow_mode_notice: "<p>Live notice.</p>",
      });
      appEvents.trigger("topic:reloaded", topic);
      await settled();

      assert
        .dom(".composer-popup.slow-mode-composer-message")
        .exists("updates popup live on topic:reloaded")
        .includesText("Keep writing, your draft is saved.")
        .includesText("Live notice.");

      setProperties(topic, {
        slow_mode_seconds: 0,
        slow_mode_allowed_groups: [],
        slow_mode_notice: null,
        slow_mode_restricted: false,
        user_last_posted_at: null,
      });
      appEvents.trigger("topic:reloaded", topic);
      await settled();

      assert
        .dom(".composer-popup.slow-mode-composer-message")
        .doesNotExist("removes popup live when slow mode turns off");

      setProperties(topic, {
        slow_mode_seconds: 600,
        slow_mode_notice: "<p>Back on.</p>",
      });
      appEvents.trigger("topic:reloaded", topic);
      await settled();

      assert
        .dom(".composer-popup.slow-mode-composer-message")
        .exists("shows popup live when slow mode turns back on")
        .includesText("Back on.");
    } finally {
      clock.restore();
    }
  });

  test("ComposerSaveButton counts down live during cooldown, re-enables at zero, and disables when restricted", async function (assert) {
    const clock = fakeTime("2026-12-18T16:09:57Z", "UTC", true);
    try {
      const currentUser = this.owner.lookup("service:current-user");
      set(currentUser, "admin", false);
      set(currentUser, "moderator", false);

      const topic = {
        id: 34,
        slow_mode_seconds: 60,
        closed: false,
        slow_mode_allowed_groups: [{ id: 11, name: "trust_level_1" }],
        slow_mode_restricted: false,
        user_last_posted_at: "2026-12-18T16:09:00Z",
      };

      const composerService = this.owner.lookup("service:composer");
      composerService.set("model", {
        replyingToTopic: true,
        disableDrafts: true,
        topic,
        saveDraft() {
          return Promise.resolve();
        },
      });

      this.noop = () => {};

      await render(
        <template>
          <ComposerSaveButton @action={{this.noop}} @label="composer.reply" />
        </template>
      );

      assert
        .dom("button.create.--slow-mode-wait")
        .isDisabled("disabled during cooldown")
        .hasText("Reply in 0:03");
      assert.dom("button.create .d-icon-hourglass-start").exists();

      clock.tick(2000);
      await settled();
      assert.dom("button.create.--slow-mode-wait").hasText("Reply in 0:01");

      clock.tick(1000);
      await settled();
      assert
        .dom("button.create")
        .isNotDisabled("re-enables when countdown reaches zero")
        .doesNotHaveClass("--slow-mode-wait");

      set(topic, "slow_mode_restricted", true);
      await settled();
      assert
        .dom("button.create")
        .isDisabled("disabled when user is restricted")
        .hasAttribute(
          "title",
          "Only members of trust_level_1 can reply while slow mode is on"
        );

      // Disabling slow mode live re-enables immediately
      setProperties(topic, {
        slow_mode_seconds: 0,
        slow_mode_restricted: false,
        slow_mode_allowed_groups: [],
      });
      await settled();
      assert
        .dom("button.create")
        .isNotDisabled("re-enables live when slow mode turns off");
    } finally {
      clock.restore();
    }
  });
});
