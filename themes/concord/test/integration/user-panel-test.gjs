import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { withPluginApi } from "discourse/lib/plugin-api";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import UserPanel from "../../discourse/components/user-panel.gjs";

module("Integration | Concord | Component | UserPanel", function (hooks) {
  setupRenderingTest(hooks);

  test("renders sidebar-footer-actions outlet when signed in", async function (assert) {
    withPluginApi((api) => {
      api.renderInOutlet(
        "sidebar-footer-actions",
        <template>
          <button
            class="btn-flat sidebar-footer-actions-button test-footer-action"
            type="button"
          >
            Action
          </button>
        </template>
      );
    });

    await render(<template><UserPanel /></template>);

    assert
      .dom(".concord-user-panel .sidebar-footer-actions .test-footer-action")
      .exists("renders the connector inside sidebar-footer-actions");
    assert
      .dom(".concord-user-panel__notifications")
      .exists("keeps the notifications button beside the outlet");
  });
});

module(
  "Integration | Concord | Component | UserPanel (anonymous)",
  function (hooks) {
    setupRenderingTest(hooks, { anonymous: true });

    test("renders sidebar-footer-actions outlet when signed out", async function (assert) {
      withPluginApi((api) => {
        api.renderInOutlet(
          "sidebar-footer-actions",
          <template>
            <button
              class="btn-flat sidebar-footer-actions-button test-footer-action"
              type="button"
            >
              Action
            </button>
          </template>
        );
      });

      await render(<template><UserPanel /></template>);

      assert
        .dom(".concord-user-panel .sidebar-footer-actions .test-footer-action")
        .exists(
          "renders the connector inside sidebar-footer-actions for visitors"
        );
      assert
        .dom(".concord-user-panel__login")
        .exists("keeps the log in button beside the outlet");
    });
  }
);
