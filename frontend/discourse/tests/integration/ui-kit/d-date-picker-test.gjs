import { focus, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DDatePicker from "discourse/ui-kit/d-date-picker";

module("Integration | ui-kit | DDatePicker", function (hooks) {
  setupRenderingTest(hooks);

  test("bound calendar", async function (assert) {
    await render(<template><DDatePicker /></template>);
    await focus(".date-picker");

    assert
      .dom(".date-picker")
      .doesNotHaveAttribute("aria-label", "keeps the field's own label");
    assert
      .dom(".pika-single .pika-day", document.body)
      .hasAttribute("tabindex", "-1", "keeps the popup out of the tab order");
  });
});
