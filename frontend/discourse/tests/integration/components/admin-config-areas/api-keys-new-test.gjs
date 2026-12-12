import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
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

      pretender.get("/admin/api/keys/scopes.json", () =>
        response({
          scopes: {
            global: [
              {
                scope_id: "global:read",
                key: "read",
                name: "read",
                params: null,
                urls: [],
              },
            ],
          },
        })
      );

      pretender.post("/admin/api/keys", (request) => {
        this.payloads.push(JSON.parse(request.requestBody));
        return response({
          key: { id: 1, key: "abcdef", truncated_key: "abcd" },
        });
      });
    });

    test("shows a placeholder for allowed IPs", async function (assert) {
      await render(<template><ApiKeysNew /></template>);

      assert
        .dom("input[name='allowed_ips']")
        .hasAttribute("placeholder", i18n("admin.api.allowed_ips_placeholder"));
    });

    test("sends parsed allowed IPs", async function (assert) {
      await render(<template><ApiKeysNew /></template>);

      await formKit().field("description").fillIn("restricted");
      await formKit().field("allowed_ips").fillIn("192.0.2.1, 198.51.100.0/24");
      await formKit().submit();

      assert.deepEqual(this.payloads[0].key.allowed_ips, [
        "192.0.2.1",
        "198.51.100.0/24",
      ]);
    });

    test("starts with the default token so new keys follow the site-wide list", async function (assert) {
      await render(<template><ApiKeysNew /></template>);

      assert.dom("input[name='allowed_ips']").hasValue("default");

      await formKit().field("description").fillIn("inherits default");
      await formKit().submit();

      assert.deepEqual(this.payloads[0].key.allowed_ips, ["default"]);
    });

    test("requires at least one entry instead of creating a key that denies everything", async function (assert) {
      await render(<template><ApiKeysNew /></template>);

      await formKit().field("description").fillIn("restricted");
      await formKit().field("allowed_ips").fillIn(" ,, | ");
      await formKit().submit();

      assert
        .form()
        .field("allowed_ips")
        .hasError(i18n("admin.api.allowed_ips_required"));
      assert.strictEqual(this.payloads.length, 0, "does not create the key");
    });
  }
);
