import EmberObject from "@ember/object";
import { click, render, rerender } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DSaveControls from "discourse/ui-kit/d-save-controls";

const noop = () => {};

module("Integration | ui-kit | DSaveControls", function (hooks) {
  setupRenderingTest(hooks);

  test("hides a success from before it rendered", async function (assert) {
    await render(
      <template><DSaveControls @action={{noop}} @saved={{true}} /></template>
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
    await rerender();
    assert.dom(".save-changes").isDisabled().hasText("Saving…");
  });
});
