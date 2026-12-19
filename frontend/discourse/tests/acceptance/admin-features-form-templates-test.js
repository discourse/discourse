import { currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

function formTemplates(needs) {
  needs.site({
    categories: [
      { id: 1, name: "General", slug: "general", form_template_ids: [1] },
    ],
  });
  needs.pretender((server, helper) => {
    server.get("/admin/customize/form-templates.json", () =>
      helper.response({
        form_templates: [
          { id: 1, name: "Bug report", template: "", is_editable: true },
        ],
      })
    );
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: {},
      })
    );
  });
}

acceptance(
  "Admin - Form templates feature, new navigation off",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ enable_form_templates: true });
    formTemplates(needs);

    test("the form templates list is today's page", async function (assert) {
      await visit("/admin/customize/form-templates");

      assert.strictEqual(currentURL(), "/admin/customize/form-templates");
      assert
        .dom(".form-templates__table .admin-list-item")
        .exists({ count: 1 });
      assert.dom(".form-templates--info").exists();
      assert
        .dom(".form-templates__table .admin-list-item")
        .includesText("General", "lists the categories using it");
      assert.dom(".admin-feature-tab").doesNotExist();
    });
  }
);

acceptance(
  "Admin - Form templates feature, new navigation on",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true, enable_form_templates: true });
    formTemplates(needs);

    test("the Form templates tab lists the templates", async function (assert) {
      await visit("/admin/features/community/composer/form-templates");

      assert.strictEqual(
        currentURL(),
        "/admin/features/community/composer/form-templates"
      );
      assert
        .dom(".admin-feature-tab .form-templates__table .admin-list-item")
        .exists({ count: 1 });
      assert.dom(".admin-feature-tab__page").doesNotExist();
    });
  }
);
