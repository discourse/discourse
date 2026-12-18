import { fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminScreenedEmails from "discourse/admin/components/admin-screened-emails";
import AdminScreenedIpAddresses from "discourse/admin/components/admin-screened-ip-addresses";
import AdminScreenedUrls from "discourse/admin/components/admin-screened-urls";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const row = { match_count: 2, created_at: "2026-12-01T00:00:00Z" };

module("Integration | Component | Admin screened lists", function (hooks) {
  setupRenderingTest(hooks);

  test("AdminScreenedEmails loads its rows", async function (assert) {
    pretender.get("/admin/logs/screened_emails.json", () =>
      response([{ ...row, id: 1, email: "spam@example.com", action: "block" }])
    );

    await render(<template><AdminScreenedEmails /></template>);
    assert.dom(".screened-emails td.email").hasText("spam@example.com");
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
