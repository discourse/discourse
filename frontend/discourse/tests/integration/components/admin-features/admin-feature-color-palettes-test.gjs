import { render, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureColorPalettes from "discourse/admin/components/admin-feature-color-palettes";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const palette = (id, name) => ({
  id,
  name,
  is_base: false,
  user_selectable: false,
  colors: [{ name: "primary", hex: "222222", default_hex: "222222" }],
});

module("Integration | Component | AdminFeatureColorPalettes", function (hooks) {
  setupRenderingTest(hooks);

  test("lists today's color palettes in the tab", async function (assert) {
    pretender.get("/admin/config/colors", () =>
      response({
        palettes: [palette(1, "Dusk"), palette(2, "Dawn")],
        extras: {},
      })
    );

    await render(<template><AdminFeatureColorPalettes /></template>);
    await waitFor(".color-palette");

    assert.dom(".color-palette").exists({ count: 2 });
    assert.dom(".color-palette__details h3").hasText("Dusk");
    assert.dom(".create-new-palette").exists("can add a palette");
  });
});
