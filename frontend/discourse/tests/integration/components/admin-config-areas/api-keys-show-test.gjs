import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import ApiKeysShow from "discourse/admin/components/admin-config-areas/api-keys-show";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { i18n } from "discourse-i18n";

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
    allowed_ips: null,
    default_allowed_ips: [],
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

    test("shows the key's own allowed IPs", async function (assert) {
      this.apiKey = apiKeyFixture({
        allowed_ips: ["192.0.2.1", "198.51.100.0/24"],
      });

      await render(
        <template><ApiKeysShow @apiKey={{this.apiKey}} /></template>
      );

      assert.dom(ROW).includesText("192.0.2.1, 198.51.100.0/24");
      assert
        .dom(`${ROW} .api-key-show__default-allowed-ips-link`)
        .doesNotExist();
    });

    test("notes when the key's list replaces a site-wide default", async function (assert) {
      this.apiKey = apiKeyFixture({
        allowed_ips: ["192.0.2.1"],
        default_allowed_ips: ["203.0.113.5"],
      });

      await render(
        <template><ApiKeysShow @apiKey={{this.apiKey}} /></template>
      );

      assert.dom(ROW).includesText("Replaces site-wide default: 203.0.113.5");
    });

    test("falls back to the site-wide default", async function (assert) {
      this.apiKey = apiKeyFixture({ default_allowed_ips: ["203.0.113.5"] });

      await render(
        <template><ApiKeysShow @apiKey={{this.apiKey}} /></template>
      );

      assert.dom(ROW).includesText("Site-wide default: 203.0.113.5");
      assert.dom(`${ROW} .api-key-show__default-allowed-ips-link`).exists();
    });

    test("shows any IP when no restriction exists", async function (assert) {
      this.apiKey = apiKeyFixture();

      await render(
        <template><ApiKeysShow @apiKey={{this.apiKey}} /></template>
      );

      assert.dom(ROW).includesText("(any IP)");
    });

    test("warns when stored entries failed to cast", async function (assert) {
      this.apiKey = apiKeyFixture({
        allowed_ips: ["192.0.2.1"],
        allowed_ips_invalid: true,
      });

      await render(
        <template><ApiKeysShow @apiKey={{this.apiKey}} /></template>
      );

      assert
        .dom(`${ROW} .api-key-show__allowed-ips.--invalid`)
        .includesText("denies all requests until corrected");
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
    });

    test("warns instead of showing any IP when the site-wide default is unparseable", async function (assert) {
      this.apiKey = apiKeyFixture({ default_allowed_ips_invalid: true });

      await render(
        <template><ApiKeysShow @apiKey={{this.apiKey}} /></template>
      );

      assert
        .dom(`${ROW} .api-key-show__allowed-ips.--invalid`)
        .includesText("site-wide default has no valid entries");
      assert.dom(ROW).doesNotIncludeText("(any IP)");
      assert.dom(`${ROW} .api-key-show__default-allowed-ips-link`).exists();
    });

    test("editing preloads the key's IPs and explains clearing", async function (assert) {
      this.apiKey = apiKeyFixture({
        allowed_ips: ["192.0.2.1", "198.51.100.0/24"],
      });

      await render(
        <template><ApiKeysShow @apiKey={{this.apiKey}} /></template>
      );
      await startEditing();

      assert
        .dom(`${ROW} input[name='allowed_ips']`)
        .hasValue("192.0.2.1, 198.51.100.0/24");
      assert
        .dom(`${ROW} .api-key-show__allowed-ips-help`)
        .includesText("Save blank");
      assert.dom(`${ROW} .api-key-show__clear-allowed-ips`).doesNotExist();
    });

    test("saves parsed IPs", async function (assert) {
      this.apiKey = apiKeyFixture();

      await render(
        <template><ApiKeysShow @apiKey={{this.apiKey}} /></template>
      );
      await saveAllowedIps("192.0.2.1, 198.51.100.0/24 | 2001:db8::/32");

      assert.true(
        this.apiKey.save.calledOnceWith({
          allowed_ips: ["192.0.2.1", "198.51.100.0/24", "2001:db8::/32"],
        })
      );
      assert.dom(`${ROW} input[name='allowed_ips']`).doesNotExist();
    });

    test("saving blank sends an empty list to clear the override", async function (assert) {
      this.apiKey = apiKeyFixture({ allowed_ips: ["192.0.2.1"] });

      await render(
        <template><ApiKeysShow @apiKey={{this.apiKey}} /></template>
      );
      await saveAllowedIps("");

      assert.true(this.apiKey.save.calledOnceWith({ allowed_ips: [] }));
    });

    test("saving an unchanged invalid list sends no update", async function (assert) {
      this.apiKey = apiKeyFixture({
        allowed_ips: [],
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

    test("an invalid list can be explicitly cleared to use the site-wide default", async function (assert) {
      this.apiKey = apiKeyFixture({
        allowed_ips: [],
        allowed_ips_invalid: true,
      });

      await render(
        <template><ApiKeysShow @apiKey={{this.apiKey}} /></template>
      );
      await startEditing();

      assert
        .dom(`${ROW} .api-key-show__allowed-ips-help`)
        .includesText("clear it");
      await click(`${ROW} .api-key-show__clear-allowed-ips`);

      assert.true(this.apiKey.save.calledOnceWith({ allowed_ips: [] }));
    });

    test("blanking an invalid list and saving does not widen it", async function (assert) {
      const toasts = this.owner.lookup("service:toasts");
      this.apiKey = apiKeyFixture({
        allowed_ips: ["192.0.2.1"],
        allowed_ips_invalid: true,
      });

      await render(
        <template><ApiKeysShow @apiKey={{this.apiKey}} /></template>
      );
      await saveAllowedIps("");

      assert.true(this.apiKey.save.notCalled, "does not save");
      assert.deepEqual(
        toasts.activeToasts.map((toast) => toast.options.data.message),
        [i18n("admin.api.allowed_ips_repair_help")]
      );
      assert.dom(`${ROW} .api-key-show__clear-allowed-ips`).exists();
    });

    test("rejects separator-only input without saving", async function (assert) {
      const toasts = this.owner.lookup("service:toasts");
      this.apiKey = apiKeyFixture({ allowed_ips: ["192.0.2.1"] });

      await render(
        <template><ApiKeysShow @apiKey={{this.apiKey}} /></template>
      );
      await saveAllowedIps(" ,, | ");

      assert.true(this.apiKey.save.notCalled, "does not save");
      assert.deepEqual(
        toasts.activeToasts.map((toast) => toast.options.data.message),
        [i18n("admin.api.allowed_ips_no_valid_entries")],
        "shows an error toast"
      );
      assert.dom(`${ROW} input[name='allowed_ips']`).exists("stays editing");
    });
  }
);
