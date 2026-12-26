import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminUserExportsTable from "discourse/admin/components/admin-user-exports-table";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { publishToMessageBus } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

module("Integration | Component | AdminUserExportsTable", function (hooks) {
  setupRenderingTest(hooks);

  // parity: users.pbc.exports-table
  test("exports a user's archive after confirming and links the new download", async function (assert) {
    let exported;
    pretender.post("/export_csv/export_entity.json", (request) => {
      exported = new URLSearchParams(request.requestBody);
      return response({});
    });
    const user = {
      id: 7,
      latest_export: {
        user_export: { filename: "old.zip", uri: "/uploads/old.zip" },
      },
    };

    await render(
      <template>
        <DialogHolder />
        <AdminUserExportsTable @model={{user}} />
      </template>
    );

    assert
      .dom(".details a.download[href='/uploads/old.zip']")
      .hasText("old.zip", "links the latest export");

    await click(".details .controls .btn");
    await click(".dialog-footer .btn-primary");
    assert.strictEqual(
      exported.get("entity"),
      "user_archive",
      "starts a user archive export"
    );
    assert.strictEqual(
      exported.get("args[export_user_id]"),
      "7",
      "for this user"
    );

    await publishToMessageBus("/user-export-progress", {
      user_export_id: 7,
      export_data: {
        user_export: { filename: "new.zip", uri: "/uploads/new.zip" },
      },
    });
    assert
      .dom(".details a.download[href='/uploads/new.zip']")
      .hasText("new.zip", "links the finished export");
  });

  // parity: users.pbc.exports-table.failed
  test("says when the export failed", async function (assert) {
    const user = { id: 7 };

    await render(
      <template>
        <DialogHolder />
        <AdminUserExportsTable @model={{user}} />
      </template>
    );
    await publishToMessageBus("/user-export-progress", {
      user_export_id: 7,
      failed: true,
    });

    assert
      .dom(".dialog-body")
      .hasText(i18n("admin.user.exports.download.export_failed"));
  });
});
