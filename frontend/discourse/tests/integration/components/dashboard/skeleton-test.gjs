import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import DashboardSkeleton from "discourse/admin/components/dashboard/skeleton";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { i18n } from "discourse-i18n";

module("Integration | Component | Dashboard | Skeleton", function (hooks) {
  setupRenderingTest(hooks);

  test("announces the section being loaded", async function (assert) {
    await render(
      <template><DashboardSkeleton @id="system" @title="System" /></template>
    );

    assert
      .dom(".db-skeleton")
      .hasAttribute("role", "status", "loading is announced")
      .hasAria(
        "label",
        i18n("admin.dashboard.loading_section", { section: "System" }),
        "the label identifies the section"
      );
    assert
      .dom(".db-section__header")
      .hasText("System", "the heading is visible during loading");
  });

  test("matches the enabled highlights and configured report sizes", async function (assert) {
    const layout = {
      highlights: ["new_signups", "new_contributors"],
      reports: [{ rows: 2, cols: 2 }],
    };
    await render(
      <template>
        <DashboardSkeleton
          @id="highlights"
          @layout={{layout}}
          @title="Highlights"
        />
        <DashboardSkeleton @id="reports" @layout={{layout}} @title="Reports" />
      </template>
    );
    assert
      .dom(".db-skeleton__kpi")
      .exists({ count: 2 }, "one placeholder per enabled metric");
    assert
      .dom(".db-skeleton__report-card.--wide.--rows-2")
      .exists({ count: 1 }, "the report spans both columns and rows");
  });
});
