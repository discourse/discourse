import { fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import ApiKeysNew from "discourse/admin/components/admin-config-areas/api-keys-new";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { i18n } from "discourse-i18n";

module(
  "Integration | Component | AdminConfigAreas | ApiKeysNew",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.payloads = [];
      this.defaults = ["0.0.0.0/0", "::/0"];

      pretender.get("/admin/api/keys/scopes.json", () =>
        response({
          default_allowed_ips: this.defaults,
          scopes: {},
        })
      );

      pretender.post("/admin/api/keys", (request) => {
        const { key } = JSON.parse(request.requestBody);
        this.payloads.push(key);
        return response({
          key: {
            ...key,
            id: 1,
            key: "abcdef",
            truncated_key: "abcd",
            default_allowed_ips: this.defaults,
          },
        });
      });
    });

    test("sends only the specified ranges, including the last typed address", async function (assert) {
      await render(<template><ApiKeysNew /></template>);
      assert
        .dom("select[name=ipMode]")
        .hasValue("site", "starts with the default");
      await formKit().field("description").fillIn("restricted");
      await formKit().field("ipMode").select("only");
      await formKit().submit();
      assert.strictEqual(
        this.payloads.length,
        0,
        "an empty custom list cannot create a key"
      );
      await fillIn("[data-name='ipAddresses'] input", "2001:db8::/32");
      await formKit().submit();
      assert.deepEqual(
        this.payloads[0].allowed_ips,
        ["2001:db8::/32"],
        "sends the range without default"
      );
      assert
        .dom(".generated-api-key__details .api-key-ip-summary")
        .includesText("2001:db8::/32", "lists the range on the summary");
    });

    test("allows cancelling creation when the default blocks all requests", async function (assert) {
      this.defaults = [];
      const confirm = sinon
        .stub(this.owner.lookup("service:dialog"), "confirm")
        .resolves(false);
      await render(<template><ApiKeysNew /></template>);
      assert
        .dom(".api-key-ip-summary__warning")
        .includesText(
          i18n("admin.api.ip.default_empty_blocked"),
          "explains why access is blocked"
        );
      await formKit().field("description").fillIn("blocked");
      await formKit().submit();
      assert.strictEqual(
        confirm.firstCall.args[0].message,
        i18n("admin.api.ip.confirm_create_blocked"),
        "confirms blocked access"
      );
      assert.strictEqual(this.payloads.length, 0, "cancel prevents creation");
    });
  }
);
