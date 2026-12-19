import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureUpcomingChanges from "discourse/admin/components/admin-feature-upcoming-changes";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module(
  "Integration | Component | AdminFeatureUpcomingChanges",
  function (hooks) {
    setupRenderingTest(hooks, { stubRouter: true });

    test("lists upcoming changes and marks them seen", async function (assert) {
      this.currentUser.set("has_new_upcoming_changes", true);
      pretender.get("/admin/config/upcoming-changes", () =>
        response({
          upcoming_changes: [
            {
              setting: "beta_sidebar",
              humanized_name: "Beta sidebar",
              description: "A new sidebar",
              plugin: null,
              value: false,
              dependents: [],
              groups: "",
              upcoming_change: {
                status: "beta",
                impact: "feature,all_members",
                impact_type: "feature",
                impact_role: "all_members",
                enabled_for: "no_one",
              },
            },
          ],
        })
      );

      await render(<template><AdminFeatureUpcomingChanges /></template>);

      assert
        .dom('.upcoming-change-row[data-upcoming-change="beta_sidebar"]')
        .exists();
      assert.false(this.currentUser.has_new_upcoming_changes);
    });
  }
);
