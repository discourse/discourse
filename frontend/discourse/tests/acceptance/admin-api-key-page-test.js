import { click, currentURL, fillIn, findAll, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

function button(label) {
  return findAll(".api-key-show button").find(
    (element) => element.textContent.trim() === i18n(label)
  );
}

acceptance("Admin - API key page", function (needs) {
  const REVOKED_AT = "2026-01-02T03:04:05Z";
  let revokedAt, refused, requests;

  needs.user({ admin: true });
  needs.hooks.beforeEach(() => {
    revokedAt = null;
    refused = false;
    requests = [];
  });
  needs.pretender((server, helper) => {
    const answer = (body) => (request) => {
      requests.push(`${request.method} ${request.url}`);
      return refused
        ? helper.response(422, { errors: ["Not this key"] })
        : helper.response(body);
    };

    server.get("/admin/api/keys", () =>
      helper.response({ keys: [], total_rows_keys: 0 })
    );
    server.get("/admin/api/keys/3", () =>
      helper.response({
        key: {
          id: 3,
          truncated_key: "abcd",
          description: "Nightly export",
          scope_mode: "global",
          revoked_at: revokedAt,
          allowed_ips: [],
          default_allowed_ips: [],
        },
      })
    );
    server.put("/admin/api/keys/3", answer({ key: { id: 3 } }));
    server.post(
      "/admin/api/keys/3/revoke",
      answer({ api_key: { revoked_at: REVOKED_AT } })
    );
    server.post(
      "/admin/api/keys/3/undo-revoke",
      answer({ api_key: { revoked_at: null } })
    );
    server.delete("/admin/api/keys/3", answer({ success: "OK" }));
  });

  // parity: api-keys.show.revoke-restore
  test("revokes and restores the key in place", async function (assert) {
    await visit("/admin/features/api-keys/api-keys/3");
    await click(button("admin.api.revoke"));
    assert.strictEqual(button("admin.api.revoke"), undefined);

    await click(button("admin.api.undo_revoke"));
    assert.dom(button("admin.api.revoke")).exists();
    assert.deepEqual(requests, [
      "POST /admin/api/keys/3/revoke",
      "POST /admin/api/keys/3/undo-revoke",
    ]);
  });

  // parity: api-keys.show.delete
  test("deletes a revoked key and goes back to the list", async function (assert) {
    revokedAt = REVOKED_AT;
    await visit("/admin/features/api-keys/api-keys/3");
    await click(button("admin.api.delete"));

    assert.deepEqual(requests, ["DELETE /admin/api/keys/3"]);
    assert.strictEqual(currentURL(), "/admin/features/api-keys/api-keys");
  });

  // parity: api-keys.show.refused
  test("a refused change leaves the key as it was", async function (assert) {
    refused = true;

    await visit("/admin/features/api-keys/api-keys/3");
    await click(button("admin.api.revoke"));
    assert.dom(".dialog-body").includesText("Not this key");
    await click(".dialog-footer .btn-primary");
    assert.dom(button("admin.api.revoke")).exists();

    await click(button("admin.api_keys.edit"));
    await fillIn("[name=description]", "Hourly export");
    await click(button("admin.api_keys.save"));
    assert.dom(".dialog-body").includesText("Not this key");
    assert.dom("[name=description]").hasValue("Hourly export");
    await click(".dialog-footer .btn-primary");

    revokedAt = REVOKED_AT;
    await visit("/admin/features/api-keys/api-keys");
    await visit("/admin/features/api-keys/api-keys/3");
    await click(button("admin.api.delete"));
    assert.dom(".dialog-body").includesText("Not this key");
    assert.strictEqual(currentURL(), "/admin/features/api-keys/api-keys/3");
  });
});
