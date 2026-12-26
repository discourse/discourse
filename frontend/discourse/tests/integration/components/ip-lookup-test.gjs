import { getOwner } from "@ember/owner";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import IpLookup from "discourse/admin/components/ip-lookup";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

module("Integration | Component | IpLookup", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    pretender.get("/admin/users/ip-info", ({ queryParams }) =>
      response({
        hostname: `host-${queryParams.ip}`,
        location: "Lyon, France",
        organization: "Example Telecom",
      })
    );
    pretender.get("/admin/users/total-others-with-same-ip", () =>
      response({ total: 1 })
    );
    pretender.get("/admin/users/list/active.json", () =>
      response([{ id: 9, username: "twin", trust_level: 0 }])
    );
  });

  // parity: users.show.ip-lookup
  test("shows where the address is and who else used it", async function (assert) {
    await render(
      <template><IpLookup @ip="192.0.2.7" @userId={{3}} /></template>
    );
    await click(".btn");

    assert.dom(".location-box").includesText("host-192.0.2.7");
    assert.dom(".location-box").includesText("Lyon, France");
    assert.dom(".location-box").includesText("Example Telecom");
    assert.dom(".other-accounts .count").hasText("1");
    assert.dom(".location-box").includesText("twin");
  });

  // parity: users.show.ip-lookup.delete-others
  test("deletes the other accounts after a confirmation", async function (assert) {
    const confirm = sinon.stub(
      getOwner(this).lookup("service:dialog"),
      "yesNoConfirm"
    );
    pretender.delete(
      "/admin/users/delete-others-with-same-ip.json",
      ({ requestBody }) => {
        assert.step(`all but ${parsePostData(requestBody).exclude}`);
        return response({});
      }
    );

    await render(
      <template><IpLookup @ip="192.0.2.7" @userId={{3}} /></template>
    );
    await click(".btn");
    await click(".location-box .btn-danger");
    assert.strictEqual(
      confirm.firstCall.args[0].message,
      i18n("ip_lookup.confirm_delete_other_accounts")
    );
    assert.verifySteps([]);

    await confirm.firstCall.args[0].didConfirm();
    assert.verifySteps(["all but 3"]);
  });

  // parity: users.show.ip-lookup.copy
  test("copies what it found", async function (assert) {
    const copy = sinon.stub(navigator.clipboard, "writeText").resolves();

    await render(
      <template><IpLookup @ip="192.0.2.7" @userId={{3}} /></template>
    );
    await click(".btn");
    await click(".location-box__controls .btn");

    assert.deepEqual(copy.firstCall.args[0].split("\n"), [
      "IP: 192.0.2.7",
      `${i18n("ip_lookup.hostname")}: host-192.0.2.7`,
      `${i18n("ip_lookup.location")}: Lyon, France`,
      `${i18n("ip_lookup.organisation")}: Example Telecom`,
    ]);
  });
});
