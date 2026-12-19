import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import ApiKeyItem from "discourse/admin/components/api-key-item";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | ApiKeyItem", function (hooks) {
  setupRenderingTest(hooks);

  // parity: api-keys.item.scope-modes
  test("global scope mode", async function (assert) {
    const apiKey = {
      scope_mode: "global",
      ip_access: "any",
    };

    await render(<template><ApiKeyItem @apiKey={{apiKey}} /></template>);

    assert.dom(".key-scope .d-icon-globe").exists();
    assert.dom(".key-scope").includesText("Global");
    assert
      .dom(".key-ip-access .d-table__value-wrapper")
      .hasText("Any", "shows any IP access");
  });

  // parity: api-keys.item.scope-modes
  test("read-only scope mode", async function (assert) {
    const apiKey = {
      scope_mode: "read_only",
      ip_access: "restricted",
    };

    await render(<template><ApiKeyItem @apiKey={{apiKey}} /></template>);

    assert.dom(".key-scope .d-icon-eye").exists();
    assert.dom(".key-scope").includesText("Read-only");
    assert
      .dom(".key-ip-access .d-table__value-wrapper")
      .hasText("Restricted", "shows restricted IP access");
  });

  // parity: api-keys.item.scope-modes
  test("granular scope mode", async function (assert) {
    const apiKey = {
      scope_mode: "granular",
      ip_access: "blocked",
    };

    await render(<template><ApiKeyItem @apiKey={{apiKey}} /></template>);

    assert.dom(".key-scope .d-icon-bullseye").exists();
    assert.dom(".key-scope").includesText("Granular");
    assert
      .dom(".key-ip-access .status-label.--critical")
      .hasText("Blocked", "shows blocked IP access");
  });

  // parity: api-keys.item.unrecognized-ip
  test("unrecognized IP access", async function (assert) {
    const apiKey = {
      scope_mode: "global",
      ip_access: "unexpected",
    };

    await render(<template><ApiKeyItem @apiKey={{apiKey}} /></template>);

    assert
      .dom(".key-ip-access .d-table__value-wrapper")
      .doesNotExist("does not render a value wrapper");
    assert
      .dom(".key-ip-access .status-label")
      .doesNotExist("does not render a status badge");
  });
});
