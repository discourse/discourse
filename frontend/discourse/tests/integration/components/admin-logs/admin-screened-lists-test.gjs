import { click, fillIn, render, settled, waitUntil } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminScreenedEmails from "discourse/admin/components/admin-screened-emails";
import AdminScreenedIpAddresses from "discourse/admin/components/admin-screened-ip-addresses";
import AdminScreenedUrls from "discourse/admin/components/admin-screened-urls";
import AdminSearchLogsList from "discourse/admin/components/admin-search-logs-list";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

const row = { match_count: 2, created_at: "2026-12-01T00:00:00Z" };

module("Integration | Component | Admin screened lists", function (hooks) {
  setupRenderingTest(hooks);

  // parity: logs.screened-emails.allow
  test("AdminScreenedEmails lists its rows with Allow and an export", async function (assert) {
    this.currentUser.can_see_emails = true;
    this.currentUser.can_see_ip = true;
    pretender.get("/admin/logs/screened_emails.json", () =>
      response([
        {
          ...row,
          id: 1,
          email: "spam@example.com",
          action: "block",
          ip_address: "10.0.0.1",
        },
      ])
    );

    await render(<template><AdminScreenedEmails /></template>);
    assert.dom(".screened-emails td.email").hasText("spam@example.com");
    assert.dom(".screened-emails td.ip_address").includesText("10.0.0.1");
    assert
      .dom(".screened-emails .admin-list-item .btn")
      .hasText(i18n("admin.logs.screened_emails.actions.allow"));
    assert.dom(".d-page-subheader__actions .screened-email-export").exists();
  });

  // parity: logs.screened-emails.no-ip-permission
  test("AdminScreenedEmails leaves out IPs and the export without permission to see IPs", async function (assert) {
    this.currentUser.can_see_emails = true;
    this.currentUser.can_see_ip = false;
    pretender.get("/admin/logs/screened_emails.json", () =>
      response([{ ...row, id: 1, email: "spam@example.com", action: "block" }])
    );

    await render(<template><AdminScreenedEmails /></template>);
    assert.dom(".screened-emails td.email").hasText("spam@example.com");
    assert.dom(".screened-emails .ip_address").doesNotExist();
    assert.dom(".screened-email-export").doesNotExist();
  });

  test("AdminScreenedUrls loads its rows, with an export", async function (assert) {
    pretender.get("/admin/logs/screened_urls.json", () =>
      response([{ ...row, domain: "spam.example", action: "do_nothing" }])
    );

    await render(<template><AdminScreenedUrls /></template>);
    assert.dom(".screened-urls td.domain").hasText("spam.example");
    assert.dom(".d-page-subheader__actions .screened-url-export").exists();
  });

  test("AdminScreenedIpAddresses loads and filters its rows, with an export", async function (assert) {
    pretender.get("/admin/logs/screened_ip_addresses.json", (request) => {
      assert.step(request.queryParams.filter || "all");
      return response([
        { ...row, id: 1, ip_address: "10.0.0.1", action_name: "block" },
      ]);
    });

    await render(<template><AdminScreenedIpAddresses /></template>);
    assert.dom(".screened-ip-addresses .admin-list-item").exists();
    assert.dom(".d-page-subheader__actions .screened-ip-export").exists();

    await fillIn(".d-filter-controls__input", "10.0");
    await click(".d-filter-controls__reset");
    assert.verifySteps(["all", "10.0", "all"]);
  });

  test("AdminScreenedIpAddresses ignores a slower answer to an earlier search", async function (assert) {
    const answers = {};
    const list = (ip_address) =>
      response([{ ...row, id: 1, ip_address, action_name: "block" }]);
    pretender.get(
      "/admin/logs/screened_ip_addresses.json",
      ({ queryParams: { filter } }) =>
        filter
          ? new Promise((resolve) => (answers[filter] = resolve))
          : list("10.0.0.1")
    );

    await render(<template><AdminScreenedIpAddresses /></template>);
    fillIn(".d-filter-controls__input", "1");
    await waitUntil(() => answers["1"]);
    fillIn(".d-filter-controls__input", "192");
    await waitUntil(() => answers["192"]);
    answers["192"](list("192.0.2.1"));
    answers["1"](list("10.0.0.1"));
    await settled();

    assert.dom(".screened-ip-addresses td.ip_address").hasText("192.0.2.1");
  });

  // parity: logs.screened-ips.edit
  // parity: logs.screened-ips.delete
  test("AdminScreenedIpAddresses edits and deletes a row from its menu", async function (assert) {
    pretender.get("/admin/logs/screened_ip_addresses.json", () =>
      response([
        { ...row, id: 1, ip_address: "10.0.0.1", action_name: "block" },
      ])
    );
    pretender.put("/admin/logs/screened_ip_addresses/1.json", (request) => {
      assert.step(new URLSearchParams(request.requestBody).get("ip_address"));
      return response({ success: "OK" });
    });
    pretender.delete("/admin/logs/screened_ip_addresses/1.json", () => {
      assert.step("deleted");
      return response({ success: "OK" });
    });

    await render(
      <template>
        <AdminScreenedIpAddresses />
        <DialogHolder />
      </template>
    );
    await click(".screened-ip-menu");
    await click(".screened-ip-edit");
    await fillIn(".screened-ip-addresses td.ip_address input", "10.0.0.9");
    await click(".screened-ip-addresses .btn-flat");
    assert
      .dom(".screened-ip-addresses td.ip_address")
      .hasText("10.0.0.1", "Cancel restores the address");

    await click(".screened-ip-menu");
    await click(".screened-ip-edit");
    await fillIn(".screened-ip-addresses td.ip_address input", "10.0.0.2");
    await click(".screened-ip-save");
    assert.dom(".screened-ip-addresses td.ip_address").hasText("10.0.0.2");

    await click(".screened-ip-menu");
    await click(".screened-ip-delete");
    assert.dom(".dialog-body").hasText(
      i18n("admin.logs.screened_ips.delete_confirm", {
        ip_address: "10.0.0.2",
      })
    );
    await click(".dialog-footer .btn-primary");
    assert.dom(".admin-screened-ip-addresses__empty").exists();
    assert.verifySteps(["10.0.0.2", "deleted"]);
  });

  // parity: logs.screened-ips.delete.refused
  test("AdminScreenedIpAddresses keeps an address that can't be deleted", async function (assert) {
    pretender.get("/admin/logs/screened_ip_addresses.json", () =>
      response([
        { ...row, id: 1, ip_address: "10.0.0.1", action_name: "block" },
      ])
    );
    pretender.delete("/admin/logs/screened_ip_addresses/1.json", () =>
      response(500, {})
    );
    await render(
      <template>
        <AdminScreenedIpAddresses />
        <DialogHolder />
      </template>
    );
    await click(".screened-ip-menu");
    await click(".screened-ip-delete");
    await click(".dialog-footer .btn-primary");

    assert.dom(".dialog-body").exists();
    assert.dom(".screened-ip-addresses td.ip_address").hasText("10.0.0.1");
  });

  // parity: logs.screened-ips.allow-block
  // parity: logs.screened-ips.edit.refused
  test("AdminScreenedIpAddresses allows, blocks and refuses in the row", async function (assert) {
    pretender.get("/admin/logs/screened_ip_addresses.json", () =>
      response([
        { ...row, id: 1, ip_address: "10.0.0.1", action_name: "block" },
      ])
    );
    pretender.put("/admin/logs/screened_ip_addresses/1.json", (request) => {
      const params = new URLSearchParams(request.requestBody);
      assert.step(`${params.get("action_name")} ${params.get("ip_address")}`);
      return params.get("ip_address") === "nonsense"
        ? response(422, { errors: ["Not an address"] })
        : response({ success: "OK" });
    });
    await render(
      <template>
        <AdminScreenedIpAddresses />
        <DialogHolder />
      </template>
    );

    await click(".screened-ip-addresses .btn .d-icon-check");
    assert.dom(".screened-ip-addresses td.action .d-icon-check").exists();
    await click(".screened-ip-addresses .btn .d-icon-ban");
    assert.dom(".screened-ip-addresses td.action .d-icon-ban").exists();

    await click(".screened-ip-menu");
    await click(".screened-ip-edit");
    await fillIn(".screened-ip-addresses td.ip_address input", "nonsense");
    await click(".screened-ip-save");
    assert.dom(".dialog-body").includesText("Not an address");
    assert
      .dom(".screened-ip-addresses td.ip_address input")
      .hasValue("nonsense");
    assert.verifySteps([
      "do_nothing 10.0.0.1",
      "block 10.0.0.1",
      "block nonsense",
    ]);
  });

  // parity: logs.screened-emails.export
  // parity: logs.screened-ips.export
  // parity: logs.screened-urls.export
  test("each screened list exports its own entity as CSV", async function (assert) {
    this.currentUser.can_see_emails = true;
    this.currentUser.can_see_ip = true;
    pretender.get("/admin/logs/screened_emails.json", () => response([]));
    pretender.get("/admin/logs/screened_ip_addresses.json", () => response([]));
    pretender.get("/admin/logs/screened_urls.json", () => response([]));
    pretender.post("/export_csv/export_entity.json", (request) => {
      assert.step(new URLSearchParams(request.requestBody).get("entity"));
      return response({ success: true });
    });

    for (const [List, entity] of [
      [AdminScreenedEmails, "screened_email"],
      [AdminScreenedIpAddresses, "screened_ip"],
      [AdminScreenedUrls, "screened_url"],
    ]) {
      await render(
        <template>
          <List />
          <DialogHolder />
        </template>
      );
      await click(`.${entity.replace("_", "-")}-export`);

      assert
        .dom(".dialog-body")
        .hasText(i18n("admin.export_csv.success"), `${entity} export starts`);
      await click(".dialog-footer .btn-primary");
    }

    assert.verifySteps(["screened_email", "screened_ip", "screened_url"]);
  });

  test("an empty screened list shows the empty state", async function (assert) {
    this.currentUser.can_see_emails = true;
    this.currentUser.can_see_ip = true;
    pretender.get("/admin/logs/screened_emails.json", () => response([]));
    pretender.get("/admin/logs/screened_ip_addresses.json", () => response([]));
    pretender.get("/admin/logs/screened_urls.json", () => response([]));

    for (const [List, name] of [
      [AdminScreenedEmails, "emails"],
      [AdminScreenedIpAddresses, "ip-addresses"],
      [AdminScreenedUrls, "urls"],
    ]) {
      await render(<template><List /></template>);

      assert
        .dom(`.admin-screened-${name}__empty .empty-state__title`)
        .hasText(i18n("search.no_results"), name);
    }
  });

  test("AdminSearchLogsList shows the empty state without terms", async function (assert) {
    const logs = [];

    await render(<template><AdminSearchLogsList @logs={{logs}} /></template>);

    assert
      .dom(".admin-search-logs__empty .empty-state__title")
      .hasText(i18n("search.no_results"));
  });
});
