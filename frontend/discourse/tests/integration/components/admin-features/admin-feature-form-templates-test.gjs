import { render, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureFormTemplates from "discourse/admin/components/admin-feature-form-templates";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminFeatureFormTemplates", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    for (const category of this.owner.lookup("service:site").categories) {
      category.form_template_ids = [];
    }
  });

  test("lists today's form templates in the tab", async function (assert) {
    pretender.get("/admin/customize/form-templates.json", () =>
      response({
        form_templates: [
          { id: 1, name: "Bug report", template: "", is_editable: true },
          { id: 2, name: "Feature request", template: "", is_editable: true },
        ],
      })
    );

    await render(<template><AdminFeatureFormTemplates /></template>);
    await waitFor(".form-templates__table");

    assert.dom(".form-templates__table .admin-list-item").exists({ count: 2 });
    assert.dom(".admin-list-item .col.first").hasText("Bug report");
    assert.dom(".d-page-subheader .btn-primary").exists("can add a template");
  });

  test("shows no table without templates", async function (assert) {
    pretender.get("/admin/customize/form-templates.json", () =>
      response({ form_templates: [] })
    );

    await render(<template><AdminFeatureFormTemplates /></template>);

    assert.dom(".form-templates").exists();
    assert.dom(".form-templates__table").doesNotExist();
  });
});
