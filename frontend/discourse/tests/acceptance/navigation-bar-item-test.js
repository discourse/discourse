import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import { withPluginApi } from "discourse/lib/plugin-api";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Navigation bar item", function () {
  test("renders a registered item", async function (assert) {
    withPluginApi((api) => {
      api.addNavigationBarItem({
        name: "custom",
        displayName: "Custom",
        href: "/custom",
      });
    });

    await visit("/latest");

    assert.dom(".nav-item_custom a").hasAttribute("href", "/custom");
  });
});
