import { click, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import {
  acceptance,
  loggedInUser,
} from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Admin - Logs - Screened", function (needs) {
  let ipFilter, exportedEntities, ipRequests;

  needs.user({ admin: true, can_see_emails: true, can_see_ip: true });
  needs.hooks.beforeEach(() => {
    ipFilter = null;
    exportedEntities = [];
    ipRequests = [];
  });
  needs.pretender((server, helper) => {
    server.get("/admin/logs/screened_emails.json", () =>
      helper.response([
        {
          id: 1,
          email: "spammer@example.com",
          action: "block",
          match_count: 3,
          last_match_at: null,
          created_at: "2026-01-01T00:00:00Z",
          ip_address: "10.0.0.1",
        },
      ])
    );
    server.get("/admin/logs/screened_ip_addresses.json", (request) => {
      ipFilter = request.queryParams.filter;
      return helper.response([
        {
          id: 2,
          ip_address: "10.0.0.2",
          action_name: "block",
          match_count: 1,
          last_match_at: null,
          created_at: "2026-01-01T00:00:00Z",
        },
      ]);
    });
    server.put("/admin/logs/screened_ip_addresses/2.json", (request) => {
      const params = new URLSearchParams(request.requestBody);
      ipRequests.push(
        `${params.get("action_name")} ${params.get("ip_address")}`
      );
      return params.get("ip_address") === "nonsense"
        ? helper.response(422, { errors: ["Not an address"] })
        : helper.response({ success: "OK" });
    });
    server.delete("/admin/logs/screened_ip_addresses/2.json", () => {
      ipRequests.push("DELETE");
      return helper.response({ success: "OK" });
    });
    server.post("/export_csv/export_entity.json", (request) => {
      exportedEntities.push(
        new URLSearchParams(request.requestBody).get("entity")
      );
      return helper.response({ success: true });
    });
    server.get("/admin/logs/screened_urls.json", () =>
      helper.response([
        {
          domain: "spam.example.com",
          action: "do_nothing",
          match_count: 5,
          last_match_at: null,
          created_at: "2026-01-01T00:00:00Z",
        },
      ])
    );
  });

  // parity: logs.screened-emails.list
  // parity: logs.screened-emails.allow
  test("lists screened emails with an Allow action", async function (assert) {
    await visit("/admin/logs/screened_emails");

    assert
      .dom(".screened-emails .admin-list-item .email")
      .hasText("spammer@example.com");
    assert
      .dom(".screened-emails .admin-list-item td.action")
      .hasText(i18n("admin.logs.screened_actions.block"));
    assert
      .dom(".screened-emails .admin-list-item .ip_address")
      .hasText("10.0.0.1");
    assert.dom(".screened-email-export").exists();
    // Allow reloads the page, so it's only checked for presence here.
    assert
      .dom(".screened-emails .admin-list-item .btn")
      .hasText(i18n("admin.logs.screened_emails.actions.allow"));
  });

  // parity: logs.screened-ips.list
  // parity: logs.screened-ips.filter
  test("lists screened IP addresses and filters them", async function (assert) {
    await visit("/admin/logs/screened_ip_addresses");

    assert
      .dom(".screened-ip-addresses .admin-list-item .ip_address")
      .includesText("10.0.0.2");
    assert.dom(".screened-ip-address-form").exists();

    await fillIn(".ip-address-input", "10.0");

    assert.strictEqual(ipFilter, "10.0");
  });

  // parity: logs.screened-ips.edit
  test("edits a screened IP address in its row", async function (assert) {
    await visit("/admin/logs/screened_ip_addresses");
    const ip = ".screened-ip-addresses .admin-list-item .ip_address";

    await click(".screened-ip-addresses .admin-list-item .d-icon-pencil");
    await fillIn(`${ip} input`, "10.0.0.9");
    await click(".screened-ip-addresses .btn-flat");

    assert.dom(ip).hasText("10.0.0.2", "Cancel restores the address");

    await click(`${ip} .inline-editable-field`);
    await fillIn(`${ip} input`, "10.0.0.3");
    await click(".screened-ip-addresses .admin-list-item .btn-default");

    assert.dom(ip).hasText("10.0.0.3");
    assert.deepEqual(ipRequests, ["block 10.0.0.3"]);
  });

  // parity: logs.screened-ips.edit.refused
  test("a refused address says why and stays open", async function (assert) {
    await visit("/admin/logs/screened_ip_addresses");
    const ip = ".screened-ip-addresses .admin-list-item .ip_address";

    await click(`${ip} .inline-editable-field`);
    await fillIn(`${ip} input`, "nonsense");
    await click(".screened-ip-addresses .admin-list-item .btn-default");

    assert.dom(".dialog-body").includesText("Not an address");
    assert.dom(`${ip} input`).hasValue("nonsense");
  });

  // parity: logs.screened-ips.allow-block
  test("allows a blocked address and blocks it again", async function (assert) {
    await visit("/admin/logs/screened_ip_addresses");
    const row = ".screened-ip-addresses .admin-list-item";

    await click(`${row} .btn .d-icon-check`);
    assert.dom(`${row} td.action .d-icon-check`).exists();

    await click(`${row} .btn .d-icon-ban`);
    assert.dom(`${row} td.action .d-icon-ban`).exists();
    assert.deepEqual(ipRequests, ["do_nothing 10.0.0.2", "block 10.0.0.2"]);
  });

  // parity: logs.screened-ips.delete
  test("deletes a screened IP address after confirming", async function (assert) {
    await visit("/admin/logs/screened_ip_addresses");
    await click(".screened-ip-addresses .admin-list-item .btn-danger");

    assert.dom(".dialog-body").hasText(
      i18n("admin.logs.screened_ips.delete_confirm", {
        ip_address: "10.0.0.2",
      })
    );

    await click(".dialog-footer .btn-primary");

    assert.dom(".screened-ip-addresses .admin-list-item").doesNotExist();
    assert.deepEqual(ipRequests, ["DELETE"]);
  });

  // parity: logs.screened-ips.delete.refused
  test("an address that can't be deleted stays", async function (assert) {
    pretender.delete("/admin/logs/screened_ip_addresses/2.json", () =>
      response(500, {})
    );
    await visit("/admin/logs/screened_ip_addresses");
    await click(".screened-ip-addresses .admin-list-item .btn-danger");
    await click(".dialog-footer .btn-primary");

    assert.dom(".dialog-body").exists();
    assert.dom(".screened-ip-addresses .admin-list-item").exists({ count: 1 });
  });

  // parity: logs.screened.descriptions
  test("each screened list explains what it does", async function (assert) {
    for (const [path, key] of [
      ["screened_emails", "screened_emails"],
      ["screened_ip_addresses", "screened_ips"],
      ["screened_urls", "screened_urls"],
    ]) {
      await visit(`/admin/logs/${path}`);
      assert
        .dom(".d-page-subheader__description")
        .hasText(
          i18n(
            `admin.config.staff_action_logs.sub_pages.${key}.header_description`
          ),
          `${path} has its description`
        );
    }
  });

  // parity: logs.screened-urls.list
  test("lists screened URLs grouped by domain", async function (assert) {
    await visit("/admin/logs/screened_urls");

    assert
      .dom(".screened-urls .admin-list-item .domain")
      .hasText("spam.example.com");
    assert
      .dom(".screened-urls .admin-list-item .match_count")
      .includesText("5");
  });

  // parity: logs.screened-emails.export
  // parity: logs.screened-ips.export
  // parity: logs.screened-urls.export
  test("each screened list exports its entity as CSV", async function (assert) {
    for (const [path, entity] of [
      ["screened_emails", "screened_email"],
      ["screened_ip_addresses", "screened_ip"],
      ["screened_urls", "screened_url"],
    ]) {
      await visit(`/admin/logs/${path}`);
      await click(
        `.btn[title="${i18n(`admin.export_csv.button_title.${entity}`)}"]`
      );

      assert
        .dom(".dialog-body")
        .hasText(i18n("admin.export_csv.success"), `${entity} export starts`);
      await click(".dialog-footer .btn-primary");
    }

    assert.deepEqual(exportedEntities, [
      "screened_email",
      "screened_ip",
      "screened_url",
    ]);
  });
});

acceptance(
  "Admin - Logs - Screened - moderator who can't see IP addresses",
  function (needs) {
    needs.user({
      admin: false,
      moderator: true,
      can_see_emails: true,
      can_see_ip: false,
    });
    needs.pretender((server, helper) => {
      server.get("/admin/logs/screened_emails.json", () =>
        helper.response([
          {
            id: 1,
            email: "spammer@example.com",
            action: "block",
            match_count: 3,
            last_match_at: null,
            created_at: "2026-01-01T00:00:00Z",
          },
        ])
      );
      server.get("/admin/logs/staff_action_logs", () =>
        helper.response({
          staff_action_logs: [],
          extras: { user_history_actions: [] },
        })
      );
    });

    // parity: logs.screened-emails.no-ip-permission
    test("screened emails leave out the addresses and the export", async function (assert) {
      await visit("/admin/logs/screened_emails");

      assert.dom(".screened-emails td.email").hasText("spammer@example.com");
      assert.dom(".screened-emails .ip_address").doesNotExist();
      assert.dom(".screened-email-export").doesNotExist();
    });

    // parity: logs.screened-ips.no-ip-permission
    test("screened IPs have no tab", async function (assert) {
      await visit("/admin/logs/staff_action_logs");

      assert.dom(".d-nav-submenu__tabs a[href$='screened_emails']").exists();
      assert
        .dom(".d-nav-submenu__tabs a[href$='screened_ip_addresses']")
        .doesNotExist();
    });

    // parity: logs.screened-emails.no-email-permission
    test("screened emails have no tab without permission to see emails", async function (assert) {
      loggedInUser().can_see_emails = false;
      await visit("/admin/logs/staff_action_logs");

      assert.dom(".d-nav-submenu__tabs a[href$='screened_urls']").exists();
      assert
        .dom(".d-nav-submenu__tabs a[href$='screened_emails']")
        .doesNotExist();
    });
  }
);
