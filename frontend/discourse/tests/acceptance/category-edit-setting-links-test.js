import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Category Edit - email-in setting link", function (needs) {
  needs.user();
  needs.settings({ email_in: false });

  // parity: category-management.pbc.email-in-setting-link
  test("links the disabled email-in notice to the setting", async function (assert) {
    await visit("/c/bug/edit/settings");

    assert
      .dom(
        "a[href='/admin/site_settings/category/all_results?filter=email_in']"
      )
      .exists("links to the email-in setting while it is off");
  });
});
