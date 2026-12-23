import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import Select from "discourse/plugins/styleguide/discourse/components/sections/molecules/select";

const SECTION = { id: "select", category: "molecules" };

module("Styleguide | Integration | select page views", function (hooks) {
  setupRenderingTest(hooks);

  test("the Guide tab is open by default", async function (assert) {
    await render(<template><Select @section={{SECTION}} /></template>);

    assert
      .dom(".styleguide-subnav.--views a.active")
      .hasAttribute("data-test-styleguide-subnav-link", "start");
    assert.dom("[data-test-styleguide-group]").exists("a Guide group shows");
  });

  test("a Guide group keeps the Guide tab active", async function (assert) {
    await render(
      <template><Select @group="selection" @section={{SECTION}} /></template>
    );

    assert
      .dom(".styleguide-subnav.--views a.active")
      .hasAttribute("data-test-styleguide-subnav-link", "start");
    assert.dom('[data-test-styleguide-group="selection"]').exists();
  });
});
