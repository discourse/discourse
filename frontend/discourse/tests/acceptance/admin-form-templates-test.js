import { click, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const LINK =
  ".sidebar-section[data-section-name='admin-appearance'] .sidebar-section-link[data-link-name='admin_customize_form_templates']";

acceptance("Admin | Form templates | sidebar link", function (needs) {
  needs.user({ admin: true });
  needs.settings({ enable_form_templates: true });

  // parity: form-templates.sidebar-link
  test("is listed when form templates are enabled", async function (assert) {
    await visit("/admin");
    await click(".sidebar-toggle-all-sections");

    assert.dom(LINK).exists();
  });
});

acceptance("Admin | Form templates | sidebar link disabled", function (needs) {
  needs.user({ admin: true });
  needs.settings({ enable_form_templates: false });

  // parity: form-templates.sidebar-link.disabled
  test("is hidden when form templates are disabled", async function (assert) {
    await visit("/admin");
    await click(".sidebar-toggle-all-sections");

    assert
      .dom(
        ".sidebar-section[data-section-name='admin-appearance'] .sidebar-section-link"
      )
      .exists("the section is expanded");
    assert.dom(LINK).doesNotExist();
  });
});
