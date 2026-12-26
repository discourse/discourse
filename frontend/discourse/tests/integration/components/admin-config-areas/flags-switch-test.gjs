import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import FlagsSwitch from "discourse/admin/components/admin-config-areas/flags-switch";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module(
  "Integration | Component | AdminConfigAreas | FlagsSwitch",
  function (hooks) {
    setupRenderingTest(hooks);

    test("renders the reorderable list behind its setting", async function (assert) {
      this.siteSettings.enable_new_reordering_controls = false;
      await render(<template><FlagsSwitch /></template>);
      assert.dom(".admin-flags").exists();
      assert.dom(".--drag-handle").doesNotExist();

      this.siteSettings.enable_new_reordering_controls = true;
      await render(<template><FlagsSwitch /></template>);
      assert.dom(".admin-flags .--drag-handle").exists();
    });
  }
);
