import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import ScreenedIpAddressForm from "discourse/admin/components/screened-ip-address-form";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

module("Integration | Component | ScreenedIpAddressForm", function (hooks) {
  setupRenderingTest(hooks);

  test("reports the added address and clears the input", async function (assert) {
    pretender.post("/admin/logs/screened_ip_addresses.json", (request) => {
      const params = new URLSearchParams(request.requestBody);
      return response({
        screened_ip_address: {
          id: 1,
          ip_address: params.get("ip_address"),
          action_name: params.get("action_name"),
        },
      });
    });
    const added = [];
    const recordAdded = (record) => added.push(record);

    await render(
      <template><ScreenedIpAddressForm @action={{recordAdded}} /></template>
    );
    await fillIn(".ip-address-input", "1.2.3.4");
    await click(".screened-ip-address-form .btn-default");

    assert.deepEqual(
      added.map((record) => [record.ip_address, record.action_name]),
      [["1.2.3.4", "block"]],
      "reports the saved address"
    );
    assert.dom(".ip-address-input").hasValue("", "clears the input");
    assert.dom(".ip-address-input").isFocused("focuses the input again");
  });

  test("picks the action, with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    const select = ".screened-ip-address-form .d-select";
    let saved;
    pretender.post("/admin/logs/screened_ip_addresses.json", (request) => {
      saved = new URLSearchParams(request.requestBody).get("action_name");
      return response({ screened_ip_address: { id: 1 } });
    });
    const noop = () => {};

    await render(
      <template><ScreenedIpAddressForm @action={{noop}} /></template>
    );

    assert.dSelect(select).hasValue("block");
    assert.dom(select).hasAria("label", i18n("admin.logs.action"));

    await dSelect(select).select("do_nothing");
    await fillIn(".ip-address-input", "1.2.3.4");
    await click(".screened-ip-address-form .btn-default");

    assert.strictEqual(saved, "do_nothing");
  });

  // parity: logs.screened-ips.allow-admin-option
  test("offers allowing admins only while their IP allowlist is on", async function (assert) {
    const actions = async () => {
      const select = selectKit(".screened-ip-address-form .combo-box");
      await select.expand();
      return select.displayedContent().map((action) => action.id);
    };

    await render(<template><ScreenedIpAddressForm /></template>);
    assert.deepEqual(await actions(), ["block", "do_nothing"]);

    this.siteSettings.use_admin_ip_allowlist = true;
    await render(<template><ScreenedIpAddressForm /></template>);
    assert.deepEqual(await actions(), ["block", "do_nothing", "allow_admin"]);
  });
});
