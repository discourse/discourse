import { render, select } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureEmailTemplates from "discourse/admin/components/admin-feature-email-templates";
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

      await select(".d-filter-controls__dropdown", "true");
      assert.dom(".email-templates-list__row").exists({ count: 1 });
    });
  }
);
