import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import ApiKeysShow from "discourse/admin/components/admin-config-areas/api-keys-show";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

const ROW = ".api-key-show__allowed-ips-row";

function apiKeyFixture(overrides = {}) {
  return {
    truncatedKey: "abcd ...",
    description: "my key",
    user: null,
    created_at: "2026-12-01T00:00:00Z",
    updated_at: "2026-12-01T00:00:00Z",
    last_used_at: null,
    revoked_at: null,
    api_key_scopes: [],
    allowed_ips: ["default"],
    default_allowed_ips: ["0.0.0.0/0", "::/0"],
    allowed_ips_invalid: false,
    default_allowed_ips_invalid: false,
    save: sinon.stub().resolves(),
    ...overrides,
  };
}

async function startEditing() {
  await click(`${ROW} .controls .btn`);
}

async function saveAllowedIps(value) {
  await startEditing();
  await fillIn(`${ROW} input[name='allowed_ips']`, value);
  await click(`${ROW} .controls .btn`);
}

module(
  "Integration | Component | AdminConfigAreas | ApiKeysShow",
  function (hooks) {
    setupRenderingTest(hooks);

    test("shows the key's ACL and what the default token expands to", async function (assert) {
      this.apiKey = apiKeyFixture({
        allowed_ips: ["2001:db8:42::/64", "default"],
        default_allowed_ips: ["192.0.2.0/24"],
      });

      await render(
        <template><ApiKeysShow @apiKey={{this.apiKey}} /></template>
      );

      assert
        .dom(`${ROW} .api-key-show__allowed-ips`)
        .hasText("2001:db8:42::/64, default");
      assert
        .dom(`${ROW} .api-key-show__default-allowed-ips`)
        .hasText("Site-wide default: 192.0.2.0/24");
      assert.dom(`${ROW} .api-key-show__default-allowed-ips-link`).exists();
    });

    test("omits the site-wide default when the key does not include it", async function (assert) {
      this.apiKey = apiKeyFixture({ allowed_ips: ["192.0.2.1"] });

      await render(
        <template><ApiKeysShow @apiKey={{this.apiKey}} /></template>
      );

      assert.dom(`${ROW} .api-key-show__allowed-ips`).hasText("192.0.2.1");
      assert.dom(`${ROW} .api-key-show__default-allowed-ips`).doesNotExist();
      assert
        .dom(`${ROW} .api-key-show__default-allowed-ips-link`)
        .doesNotExist();
    });

    test("warns that an empty ACL denies all requests", async function (assert) {
      this.apiKey = apiKeyFixture({ allowed_ips: [] });

      await render(
        <template><ApiKeysShow @apiKey={{this.apiKey}} /></template>
      );

      assert
        .dom(`${ROW} .api-key-show__allowed-ips.--invalid`)
        .includesText("denies all requests");
    });

    test("warns that a key relying only on an empty default denies all requests", async function (assert) {
      this.apiKey = apiKeyFixture({
        allowed_ips: ["default"],
        default_allowed_ips: [],
      });

      await render(
        <template><ApiKeysShow @apiKey={{this.apiKey}} /></template>
      );

      assert
        .dom(`${ROW} .api-key-show__default-allowed-ips.--invalid`)
        .includesText("this key denies all requests");
    });

    test("warns that an empty default leaves only the key's own addresses", async function (assert) {
      this.apiKey = apiKeyFixture({
        allowed_ips: ["192.0.2.1", "default"],
        default_allowed_ips: [],
        default_allowed_ips_invalid: true,
      });

      await render(
        <template><ApiKeysShow @apiKey={{this.apiKey}} /></template>
      );

      assert
        .dom(`${ROW} .api-key-show__default-allowed-ips.--invalid`)
        .includesText("only accepts requests from its own addresses");
    });

    test("warns when stored entries failed to cast", async function (assert) {
      this.apiKey = apiKeyFixture({
        allowed_ips: ["192.0.2.1", "default"],
        allowed_ips_invalid: true,
      });

      await render(
        <template><ApiKeysShow @apiKey={{this.apiKey}} /></template>
      );

      assert
        .dom(`${ROW} .api-key-show__allowed-ips.--invalid`)
        .includesText("denies all requests until corrected");
      assert.dom(`${ROW} .api-key-show__default-allowed-ips`).doesNotExist();
    });

    test("editing preloads the ACL and explains the format", async function (assert) {
      this.apiKey = apiKeyFixture({
        allowed_ips: ["192.0.2.1", "default"],
      });

      await render(
        <template><ApiKeysShow @apiKey={{this.apiKey}} /></template>
      );
      await startEditing();

      assert
        .dom(`${ROW} input[name='allowed_ips']`)
        .hasValue("192.0.2.1, default");
      assert
        .dom(`${ROW} .api-key-show__allowed-ips-help`)
        .includesText('Add "default"');
      assert.dom(`${ROW} .api-key-show__reset-allowed-ips`).doesNotExist();
    });

    test("saves parsed entries including the default token", async function (assert) {
      this.apiKey = apiKeyFixture();

      await render(
        <template><ApiKeysShow @apiKey={{this.apiKey}} /></template>
      );
      await saveAllowedIps(
        "192.0.2.1, 198.51.100.0/24 | 2001:db8::/32 default"
      );

      assert.true(
        this.apiKey.save.calledOnceWith({
          allowed_ips: [
            "192.0.2.1",
            "198.51.100.0/24",
            "2001:db8::/32",
            "default",
          ],
        })
      );
      assert.dom(`${ROW} input[name='allowed_ips']`).doesNotExist();
    });

    test("saving blank sends an empty ACL", async function (assert) {
      this.apiKey = apiKeyFixture({ allowed_ips: ["192.0.2.1"] });

      await render(
        <template><ApiKeysShow @apiKey={{this.apiKey}} /></template>
      );
      await saveAllowedIps(" ,, | ");

      assert.true(this.apiKey.save.calledOnceWith({ allowed_ips: [] }));
    });

    test("keeps the invalid-entries warning visible while editing", async function (assert) {
      this.apiKey = apiKeyFixture({
        allowed_ips: ["192.0.2.1"],
        allowed_ips_invalid: true,
      });

      await render(
        <template><ApiKeysShow @apiKey={{this.apiKey}} /></template>
      );
      await startEditing();

      assert.dom(`${ROW} input[name='allowed_ips']`).hasValue("192.0.2.1");
      assert
        .dom(`${ROW} .api-key-show__allowed-ips.--invalid`)
        .includesText("denies all requests until corrected");
      assert
        .dom(`${ROW} .api-key-show__allowed-ips-help`)
        .includesText("reset it");
    });

    test("saving an unchanged invalid list sends no update", async function (assert) {
      this.apiKey = apiKeyFixture({
        allowed_ips: ["192.0.2.1"],
        allowed_ips_invalid: true,
      });

      await render(
        <template><ApiKeysShow @apiKey={{this.apiKey}} /></template>
      );
      await startEditing();
      await click(`${ROW} .controls .btn`);

      assert.true(this.apiKey.save.notCalled, "does not save");
      assert
        .dom(`${ROW} .api-key-show__allowed-ips.--invalid`)
        .includesText("denies all requests until corrected");
    });

    test("an invalid list can be reset to the site-wide default", async function (assert) {
      this.apiKey = apiKeyFixture({
        allowed_ips: [],
        allowed_ips_invalid: true,
      });

      await render(
        <template><ApiKeysShow @apiKey={{this.apiKey}} /></template>
      );
      await startEditing();
      await click(`${ROW} .api-key-show__reset-allowed-ips`);

      assert.true(
        this.apiKey.save.calledOnceWith({ allowed_ips: ["default"] })
      );
    });
  }
);
