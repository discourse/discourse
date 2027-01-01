import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import ColorPalettes from "discourse/admin/components/admin-config-areas/color-palettes";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module(
  "Integration | Component | AdminConfigAreas | ColorPalettes",
  function (hooks) {
    setupRenderingTest(hooks);

    test("starts a new palette from its button", async function (assert) {
      const palettes = {
        displayedPalettes: [],
        dropdownOptions: [],
        searchableProps: ["name"],
        newColorScheme: () => assert.step("new"),
      };

      await render(
        <template><ColorPalettes @palettes={{palettes}} /></template>
      );
      await click(".create-new-palette");

      assert.verifySteps(["new"]);
    });
  }
);
