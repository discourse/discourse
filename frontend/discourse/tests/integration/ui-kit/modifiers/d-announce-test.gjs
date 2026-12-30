import { tracked } from "@glimmer/tracking";
import { trustHTML } from "@ember/template";
import { render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dAnnounce from "discourse/ui-kit/modifiers/d-announce";

function announcements(owner) {
  return owner
    .lookup("service:a11y")
    .announcementHistory.map(({ text, type }) => ({ text, type }));
}

module("Integration | ui-kit | Modifier | dAnnounce", function (hooks) {
  setupRenderingTest(hooks);

  test("announces rendered text politely on insert by default", async function (assert) {
    await render(
      <template>
        <div {{dAnnounce}}> Saved changes </div>
      </template>
    );

    assert.deepEqual(
      announcements(this.owner),
      [{ text: "Saved changes", type: "polite" }],
      "trims and announces the element text politely"
    );
  });

  test("respects the priority and clearDelay arguments", async function (assert) {
    await render(
      <template>
        <div {{dAnnounce clearDelay=4500 priority="assertive"}}>
          Could not save
        </div>
      </template>
    );

    const a11y = this.owner.lookup("service:a11y");
    assert.deepEqual(
      announcements(this.owner),
      [{ text: "Could not save", type: "assertive" }],
      "announces with assertive priority"
    );
    assert.strictEqual(
      a11y.liveRegionClearDelay("assertive"),
      4500,
      "forwards clearDelay to the a11y service"
    );
  });

  test("announces again when the rendered text changes in place", async function (assert) {
    const message = tracked("First error");

    await render(
      <template>
        <div {{dAnnounce priority="assertive" watch=message.value}}>
          {{message.value}}
        </div>
      </template>
    );

    message.value = "Second error";
    await settled();

    assert.deepEqual(
      announcements(this.owner),
      [
        { text: "First error", type: "assertive" },
        { text: "Second error", type: "assertive" },
      ],
      "announces each distinct message"
    );
  });

  test("announces plain text from trusted HTML and updates when HTML changes", async function (assert) {
    const html = tracked(
      trustHTML('Check <a href="/reset">password reset</a>')
    );

    await render(
      <template>
        <div {{dAnnounce priority="assertive" watch=html.value}}>
          {{html.value}}
        </div>
      </template>
    );

    html.value = trustHTML("<strong>Account locked</strong>");
    await settled();

    assert.deepEqual(
      announcements(this.owner),
      [
        { text: "Check password reset", type: "assertive" },
        { text: "Account locked", type: "assertive" },
      ],
      "extracts text content from HTML on insert and update"
    );
  });

  test("does not re-announce when an unrelated tracked dependency updates", async function (assert) {
    const message = tracked("Wrong password");
    const unrelated = tracked(1);
    const derivedMessage = () => (unrelated.value > 0 ? message.value : "");

    await render(
      <template>
        <div {{dAnnounce priority="assertive" watch=(derivedMessage)}}>
          {{message.value}}
        </div>
      </template>
    );

    unrelated.value = 2;
    await settled();

    assert.deepEqual(
      announcements(this.owner),
      [{ text: "Wrong password", type: "assertive" }],
      "stays silent when unrelated state invalidates without changing text"
    );
  });

  test("re-announces identical text when key changes", async function (assert) {
    const message = tracked("Wrong password");
    const attempt = tracked(1);

    await render(
      <template>
        <div
          {{dAnnounce
            key=attempt.value
            priority="assertive"
            watch=message.value
          }}
        >
          {{message.value}}
        </div>
      </template>
    );

    attempt.value = 2;
    await settled();

    assert.deepEqual(
      announcements(this.owner),
      [
        { text: "Wrong password", type: "assertive" },
        { text: "Wrong password", type: "assertive" },
      ],
      "re-announces the same text when key increments"
    );
  });

  test("re-announces the same text after clearing to empty", async function (assert) {
    const message = tracked("Wrong password");

    await render(
      <template>
        <div {{dAnnounce priority="assertive" watch=message.value}}>
          {{message.value}}
        </div>
      </template>
    );

    message.value = "";
    await settled();

    message.value = "Wrong password";
    await settled();

    assert.deepEqual(
      announcements(this.owner),
      [
        { text: "Wrong password", type: "assertive" },
        { text: "Wrong password", type: "assertive" },
      ],
      "announces again after the element becomes empty and repopulates"
    );
  });

  test("stays silent when enabled is false and announces once enabled", async function (assert) {
    const enabled = tracked(false);

    await render(
      <template>
        <div {{dAnnounce enabled=enabled.value priority="assertive"}}>
          Saved
        </div>
      </template>
    );

    assert.deepEqual(
      announcements(this.owner),
      [],
      "does not announce while disabled"
    );

    enabled.value = true;
    await settled();

    assert.deepEqual(
      announcements(this.owner),
      [{ text: "Saved", type: "assertive" }],
      "announces when enabled flips to true"
    );
  });

  test("ignores empty or whitespace-only text", async function (assert) {
    await render(
      <template>
        <div {{dAnnounce}}> </div>
      </template>
    );

    assert.deepEqual(
      announcements(this.owner),
      [],
      "does not announce blank content"
    );
  });

  test("skips announcement when the element already has a live-region role or aria-live", async function (assert) {
    await render(
      <template>
        <div role="alert" {{dAnnounce priority="assertive"}}>Error one</div>
        <div role="status" {{dAnnounce}}>Status one</div>
        <div aria-live="polite" {{dAnnounce}}>Live one</div>
        <div aria-live="off" {{dAnnounce}}>Off still announces</div>
      </template>
    );

    assert.deepEqual(
      announcements(this.owner),
      [{ text: "Off still announces", type: "polite" }],
      "avoids double-announcing elements that already act as live regions"
    );
  });
});
