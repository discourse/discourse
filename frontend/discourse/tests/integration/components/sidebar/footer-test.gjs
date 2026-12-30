import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import PluginOutlet from "discourse/components/plugin-outlet";
import SidebarFooter from "discourse/components/sidebar/footer";
import { withPluginApi } from "discourse/lib/plugin-api";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | Sidebar | Footer", function (hooks) {
  setupRenderingTest(hooks);

  test("renders default footer and sidebar-footer-actions connectors", async function (assert) {
    withPluginApi((api) => {
      api.renderInOutlet(
        "sidebar-footer-actions",
        <template>
          <button class="test-footer-action" type="button">Action</button>
        </template>
      );
    });

    await render(<template><SidebarFooter /></template>);

    assert
      .dom(
        ".sidebar-footer-wrapper .sidebar-footer-actions .test-footer-action"
      )
      .exists("renders sidebar-footer-actions connector inside default footer");
  });

  test("allows sidebar-footer wrapper outlet to replace the default footer", async function (assert) {
    withPluginApi((api) => {
      api.renderInOutlet(
        "sidebar-footer",
        <template>
          <div class="custom-sidebar-footer">
            <PluginOutlet @name="sidebar-footer-actions" />
          </div>
        </template>
      );

      api.renderInOutlet(
        "sidebar-footer-actions",
        <template>
          <button class="test-footer-action" type="button">Action</button>
        </template>
      );
    });

    await render(<template><SidebarFooter /></template>);

    assert
      .dom(".sidebar-footer-wrapper")
      .doesNotExist("does not mount the default footer");
    assert
      .dom(".custom-sidebar-footer .test-footer-action")
      .exists("renders the connector inside the custom footer");
    assert
      .dom(".test-footer-action")
      .exists(
        { count: 1 },
        "mounts each sidebar-footer-actions connector once"
      );
  });
});
