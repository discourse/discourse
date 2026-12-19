import { getOwner } from "@ember/owner";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import ApiKeyItem from "discourse/admin/components/api-key-item";
import DMenus from "discourse/float-kit/components/d-menus";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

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

  test("revoking a key calls @onRevoked only for the default filter", async function (assert) {
    pretender.post("/admin/api/keys/:id/revoke", () =>
      response({ api_key: { revoked_at: "2026-01-01T00:00:00Z" } })
    );
    const store = getOwner(this).lookup("service:store");
    const onRevoked = sinon.spy();
    const revoke = async (id, filters) => {
      const apiKey = store.createRecord("api-key", {
        id,
        scope_mode: "global",
        ip_access: "any",
      });
      await render(
        <template>
          <ApiKeyItem
            @apiKey={{apiKey}}
            @filters={{filters}}
            @onRevoked={{onRevoked}}
          />
          <DMenus />
        </template>
      );
      await click(".api_key-menu-trigger");
      await click(".api_key-menu-content .btn-danger");
    };

    await revoke(1, {});
    assert.true(onRevoked.notCalled, "keeps an unfiltered list as it is");

    await revoke(2, { uses_default: true });
    assert.true(onRevoked.calledOnce, "reloads a default-filtered list");
  });
});
