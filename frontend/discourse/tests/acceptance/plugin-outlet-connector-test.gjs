import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { registerTemporaryModule } from "../helpers/temporary-module-helper.js";

acceptance("Plugin Outlet - File-based connectors", function (needs) {
  needs.hooks.beforeEach(() => {
    registerTemporaryModule(
      "discourse/plugins/my-plugin/connectors/user-profile-primary/hello",
      <template>
        <span class="hello-username">{{@outletArgs.model.username}}</span>
      </template>
    );
    registerTemporaryModule(
      "discourse/theme-12/connectors/user-profile-primary/goodbye",
      <template>
        <span class="bye-span">Goodbye</span>
      </template>
    );
  });

  test("renders every connector into the outlet", async function (assert) {
    await visit("/u/eviltrout");
    assert.dom(".hello-username").hasText("eviltrout");
    assert.dom(".bye-span").hasText("Goodbye");
  });
});
