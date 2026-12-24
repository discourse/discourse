import { fillIn, find, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminScreenedEmails from "discourse/admin/components/admin-screened-emails";
import AdminScreenedIpAddresses from "discourse/admin/components/admin-screened-ip-addresses";
import AdminScreenedUrls from "discourse/admin/components/admin-screened-urls";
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
    assert.dom(".screened-emails td.ip_address").hasText("10.0.0.1");
    assert
      .dom(".screened-emails .admin-list-item .btn")
      .hasText(i18n("admin.logs.screened_emails.actions.allow"));
    assert.dom(".screened-email-export").exists();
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

  test("a page header takes the exports, for who may use them", async function (assert) {
    this.currentUser.can_see_emails = true;
    this.currentUser.can_see_ip = false;
    ["emails", "ip_addresses", "urls"].forEach((list) =>
      pretender.get(`/admin/logs/screened_${list}.json`, () => response([]))
    );

    await render(
      <template>
        <div class="header"></div>
        <AdminScreenedEmails />
        <AdminScreenedIpAddresses />
        <AdminScreenedUrls />
      </template>
    );
    this.owner.lookup("service:page-header-actions").slot = find(".header");
    await settled();

    const buttons = [...document.querySelectorAll("#ember-testing .btn")];
    assert.deepEqual(
      buttons.filter((button) => button.closest(".header")).map((b) => b.title),
      [
        i18n("admin.export_csv.button_title.screened_ip"),
        i18n("admin.export_csv.button_title.screened_url"),
      ]
    );
  });

  test("AdminScreenedUrls loads its rows", async function (assert) {
    pretender.get("/admin/logs/screened_urls.json", () =>
      response([{ ...row, domain: "spam.example", action: "do_nothing" }])
    );

    await render(<template><AdminScreenedUrls /></template>);
    assert.dom(".screened-urls td.domain").hasText("spam.example");
  });

  test("AdminScreenedIpAddresses loads and filters its rows", async function (assert) {
    pretender.get("/admin/logs/screened_ip_addresses.json", (request) => {
      assert.step(request.queryParams.filter || "all");
      return response([
        { ...row, id: 1, ip_address: "10.0.0.1", action_name: "block" },
      ]);
    });

    await render(<template><AdminScreenedIpAddresses /></template>);
    assert.dom(".screened-ip-addresses .admin-list-item").exists();

    await fillIn(".ip-address-input", "10.0");
    assert.verifySteps(["all", "10.0"]);
  });
});
