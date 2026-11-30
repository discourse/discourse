import EmberObject from "@ember/object";
import { trackedObject } from "@ember/reactive/collections";
import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DSaveControls from "discourse/ui-kit/d-save-controls";

const noop = () => {};

module("Integration | ui-kit | DSaveControls", function (hooks) {
  setupRenderingTest(hooks);

  test("hides a success from before it rendered", async function (assert) {
    const state = trackedObject({ saved: true });
    const save = async () => {
      state.saved = false;
      await Promise.resolve();
      state.saved = true;
    };

    await render(
      <template>
        <DSaveControls @action={{save}} @saved={{state.saved}} />
      </template>
    );
    assert.dom(".saved").doesNotExist("an earlier save stays hidden");

    await click(".save-changes");
    assert.dom(".saved").exists("the next save is confirmed");
  });

  test("disables the button while the model saves", async function (assert) {
    const model = EmberObject.create({ isSaving: false });

    await render(
      <template><DSaveControls @action={{noop}} @model={{model}} /></template>
    );
    assert.dom(".save-changes").isEnabled().hasText("Save Changes");

    model.set("isSaving", true);
    await settled();
    assert.dom(".save-changes").isDisabled().hasText("Saving…");
  });
});
