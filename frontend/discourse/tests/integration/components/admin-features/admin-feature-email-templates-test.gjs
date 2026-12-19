import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureEmailTemplates from "discourse/admin/components/admin-feature-email-templates";
import { TabQueryParams } from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module(
  "Integration | Component | AdminFeatureEmailTemplates",
  function (hooks) {
    setupRenderingTest(hooks);

    test("lists templates sorted by title and shows only overridden ones", async function (assert) {
      pretender.get("/admin/email/templates", () =>
        response({
          email_templates: [
            { id: "b", title: "Signup", can_revert: false },
            { id: "a", title: "Admin login", can_revert: true },
          ],
        })
      );

      await render(<template><AdminFeatureEmailTemplates /></template>);
      assert
        .dom(".email-templates-list__row:first-child")
        .hasAttribute("data-template-id", "a");

      await click("#toggle-overridden");
      assert.dom(".email-templates-list__row").exists({ count: 1 });
    });

    test("starts from the tab's overridden query param", async function (assert) {
      pretender.get("/admin/email/templates", () =>
        response({
          email_templates: [
            { id: "b", title: "Signup", can_revert: false },
            { id: "a", title: "Admin login", can_revert: true },
          ],
        })
      );
      const params = new TabQueryParams({ overridden: "true" });

      await render(
        <template>
          <AdminFeatureEmailTemplates @queryParams={{params.values}} />
        </template>
      );
      assert.dom(".email-templates-list__row").exists({ count: 1 });
    });
  }
);
