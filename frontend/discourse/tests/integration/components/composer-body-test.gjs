import { click, render, settled, triggerKeyEvent } from "@ember/test-helpers";
import { module, test } from "qunit";
import ComposerBody from "discourse/components/composer-body";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | ComposerBody", function (hooks) {
  setupRenderingTest(hooks);

  test("reflects the composer state", async function (assert) {
    const appEvents = this.owner.lookup("service:app-events");
    appEvents.on("composer:opened", () => assert.step("opened"));
    appEvents.on("composer:resized", () => assert.step("resized"));

    const composer = this.owner
      .lookup("service:store")
      .createRecord("composer", {
        action: "privateMessage",
        composeState: "draft",
      });

    await render(<template><ComposerBody @composer={{composer}} /></template>);

    assert
      .dom("#reply-control")
      .hasClass("private-message")
      .hasClass("composer-action-private-message")
      .hasClass("hide-preview");
    assert.verifySteps([]);

    composer.set("composeState", "open");
    await settled();

    assert.verifySteps(["opened", "resized"]);

    composer.set("action", "reply");
    await settled();

    assert.dom("#reply-control").hasClass("composer-action-reply");
    assert.verifySteps(["resized"]);

    // The model marks <html> while open, so close it again.
    composer.set("composeState", "closed");
    await settled();

    assert.verifySteps(["resized"]);
  });

  test("forwards clicks and keys", async function (assert) {
    const step = (name) => () => assert.step(name);

    await render(
      <template>
        <ComposerBody
          @cancelled={{step "cancelled"}}
          @openIfDraft={{step "openIfDraft"}}
          @save={{step "save"}}
          @typed={{step "typed"}}
        />
      </template>
    );

    await click("#reply-control");
    await triggerKeyEvent("#reply-control", "keyup", "A");
    await triggerKeyEvent("#reply-control", "keydown", "Escape");
    await triggerKeyEvent("#reply-control", "keydown", "Enter", {
      ctrlKey: true,
    });

    assert.verifySteps(["openIfDraft", "typed", "cancelled", "save"]);
  });
});
