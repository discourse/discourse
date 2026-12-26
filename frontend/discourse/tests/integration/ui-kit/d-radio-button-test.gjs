import { trackedObject } from "@ember/reactive/collections";
import { click, render, rerender } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DRadioButton from "discourse/ui-kit/d-radio-button";

module("Integration | ui-kit | DRadioButton", function (hooks) {
  setupRenderingTest(hooks);

  test("checks the selected value and reports clicks", async function (assert) {
    const state = trackedObject({ selection: "a" });
    const onChange = (value) => (state.selection = value);

    await render(
      <template>
        <DRadioButton
          @id="radio-a"
          @name="group"
          @onChange={{onChange}}
          @selection={{state.selection}}
          @value="a"
        />
        <DRadioButton
          @id="radio-b"
          @name="group"
          @onChange={{onChange}}
          @selection={{state.selection}}
          @value="b"
        />
      </template>
    );
    assert.dom("#radio-a").isChecked("checks the selected value");
    assert.dom("#radio-b").isNotChecked();

    await click("#radio-b");
    assert.strictEqual(state.selection, "b", "reports the clicked value");

    state.selection = "a";
    await rerender();
    assert.dom("#radio-a").isChecked("follows a new selection");
    assert.dom("#radio-b").isNotChecked();
  });

  test("works without @onChange", async function (assert) {
    await render(<template><DRadioButton @id="radio" @value="a" /></template>);

    await click("#radio");
    assert.dom("#radio").isChecked("the browser checks it");
  });
});
