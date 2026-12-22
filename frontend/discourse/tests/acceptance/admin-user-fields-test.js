import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Admin - User fields", function (needs) {
  let saved;

  needs.user({ admin: true });
  needs.settings({ enable_new_reordering_controls: true });
  needs.hooks.beforeEach(() => (saved = null));
  needs.pretender((server, helper) => {
    const field = {
      id: 4,
      name: "Pronouns",
      description: "How to address you",
      field_type: "text",
      requirement: "optional",
      editable: true,
      position: 1,
    };
    server.get("/admin/config/user_fields", () =>
      helper.response({ user_fields: [field] })
    );
    server.get("/admin/config/user_fields/4", () =>
      helper.response({ user_field: field })
    );
    server.put("/admin/config/user_fields/4", (request) => {
      saved = new URLSearchParams(request.requestBody);
      return helper.response({ user_field: field });
    });
    server.delete("/admin/config/user_fields/4", () =>
      helper.response(422, { errors: ["This field is in use"] })
    );
  });

  // parity: user-fields.required.confirm-declined
  test("declining to require a field of everyone saves nothing", async function (assert) {
    await visit("/admin/config/user-fields/4/edit");
    await formKit().field("requirement").select("for_all_users");
    await formKit().submit();

    assert
      .dom(".dialog-body")
      .hasText(i18n("admin.user_fields.requirement.confirmation"));
    await click(".dialog-footer .btn-default");

    assert.strictEqual(saved, null);
    assert.strictEqual(
      currentURL(),
      "/admin/features/user-fields/user-fields/4/edit"
    );

    await formKit().submit();
    await click(".dialog-footer .btn-primary");

    assert.strictEqual(saved.get("user_field[requirement]"), "for_all_users");
    assert.strictEqual(currentURL(), "/admin/features/user-fields/user-fields");
  });

  // parity: user-fields.edit.cancel
  test("cancelling returns to the list", async function (assert) {
    await visit("/admin/config/user-fields/4/edit");
    await click(".form-kit__actions .btn-default");

    assert.strictEqual(saved, null);
    assert.strictEqual(currentURL(), "/admin/features/user-fields/user-fields");
  });

  // parity: user-fields.delete.refused
  test("a field that can't be deleted says why and stays", async function (assert) {
    await visit("/admin/config/user-fields");
    await click("[data-identifier=user_field-menu]");
    await click(".admin-user_field-item__delete");
    await click(".dialog-footer .btn-danger");

    assert.dom(".dialog-body").includesText("This field is in use");
    assert.dom(".admin-user_field-item").exists({ count: 1 });
  });
});
