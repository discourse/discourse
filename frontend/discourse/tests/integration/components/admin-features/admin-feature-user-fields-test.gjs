import { render, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureUserFields from "discourse/admin/components/admin-feature-user-fields";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminFeatureUserFields", function (hooks) {
  setupRenderingTest(hooks);

  test("lists today's user fields in the tab", async function (assert) {
    pretender.get("/admin/config/user_fields", () =>
      response({
        user_fields: [
          { id: 1, name: "Pronouns", field_type: "text", position: 1 },
          { id: 2, name: "Company", field_type: "text", position: 2 },
        ],
      })
    );

    await render(<template><AdminFeatureUserFields /></template>);
    await waitFor(".admin-user_field-item");

    assert
      .dom(".admin-user_field-item__name")
      .exists({ count: 2 })
      .hasText("Pronouns");
    assert.dom(".d-page-subheader .btn-primary").isVisible("can add a field");
  });

  test("an empty list shows its add action once", async function (assert) {
    pretender.get("/admin/config/user_fields", () =>
      response({ user_fields: [] })
    );

    await render(<template><AdminFeatureUserFields /></template>);
    await waitFor(".admin-config-area-empty-list");

    assert.dom(".admin-config-area-empty-list__cta-button").isVisible();
    assert.dom(".d-page-subheader .btn-primary").isNotVisible();
  });
});
