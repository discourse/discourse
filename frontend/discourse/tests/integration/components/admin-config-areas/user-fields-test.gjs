import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import UserFields from "discourse/admin/components/admin-config-areas/user-fields";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module(
  "Integration | Component | AdminConfigAreas | UserFields",
  function (hooks) {
    setupRenderingTest(hooks);

    test("renders the reorderable list behind its setting", async function (assert) {
      const userFields = [
        { id: 1, name: "Favourite colour", field_type: "text" },
      ];
      pretender.get("/admin/config/user_fields", () =>
        response({ user_fields: userFields })
      );

      this.siteSettings.enable_new_reordering_controls = false;
      await render(
        <template><UserFields @userFields={{userFields}} /></template>
      );
      assert.dom(".admin-user_fields").exists();
      assert.dom(".--drag-handle").doesNotExist();

      this.siteSettings.enable_new_reordering_controls = true;
      await render(
        <template><UserFields @userFields={{userFields}} /></template>
      );
      assert.dom(".admin-user_fields .--drag-handle").exists();
    });
  }
);
