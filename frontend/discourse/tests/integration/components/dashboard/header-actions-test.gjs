import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import DashboardHeaderActions from "discourse/admin/components/dashboard/header-actions";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | Dashboard | HeaderActions", function (hooks) {
  setupRenderingTest(hooks);

  test("offers the section configuration to admins only", async function (assert) {
    const endDate = new Date();
    const startDate = new Date(endDate.getTime() - 86400000);

    this.currentUser.admin = false;
    await render(
      <template>
        <DashboardHeaderActions
          @endDate={{endDate}}
          @period="last_30_days"
          @startDate={{startDate}}
        />
      </template>
    );
    assert.dom("[data-identifier='db-configure']").doesNotExist();

    this.currentUser.admin = true;
    await render(
      <template>
        <DashboardHeaderActions
          @endDate={{endDate}}
          @period="last_30_days"
          @startDate={{startDate}}
        />
      </template>
    );
    assert.dom("[data-identifier='db-configure']").exists();
  });
});
