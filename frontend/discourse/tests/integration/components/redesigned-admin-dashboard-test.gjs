import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import RedesignedAdminDashboard from "discourse/admin/components/redesigned-admin-dashboard";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | RedesignedAdminDashboard", function (hooks) {
  setupRenderingTest(hooks);

  test("waits for the configured order before showing section placeholders", async function (assert) {
    await render(
      <template>
        <RedesignedAdminDashboard
          @loadingSections={{true}}
          @requestedPeriod="last_30_days"
        />
      </template>
    );

    assert
      .dom(".db-main [role='status'] .spinner")
      .exists("the dashboard indicates loading");
    assert.dom(".db-skeleton").doesNotExist("no section order is assumed");
  });

  // parity: dashboard.sections.retry.independent
  test("failed sections keep their placeholders and retry independently", async function (assert) {
    const ids = [
      "highlights",
      "traffic",
      "engagement",
      "reports",
      "search",
      "system",
      "custom",
    ];
    const loadedSections = {
      sections: ids.map((id) => ({ id, error: true })),
      configuration: { sections: ids.map((id) => ({ id, visible: true })) },
    };
    const noop = () => {};
    const retried = [];
    const retry = (id) => retried.push(id);
    await render(
      <template>
        <RedesignedAdminDashboard
          @loadedSections={{loadedSections}}
          @loadSection={{noop}}
          @onIgnoreProblem={{noop}}
          @onRefreshProblems={{noop}}
          @problems={{array}}
          @refreshSection={{retry}}
          @reorderSections={{noop}}
          @requestedPeriod="last_7_days"
          @setCustomDateRange={{noop}}
          @setPeriod={{noop}}
          @toggleSection={{noop}}
        />
      </template>
    );
    assert
      .dom(".db-skeleton.--error [role=alert] button")
      .exists({ count: ids.length }, "each section offers a retry");
    assert
      .dom(".db-skeleton.--animation")
      .doesNotExist("failed sections stop animating");
    assert
      .dom(".db-skeleton[role=status]")
      .doesNotExist("failed sections are not announced as loading");
    await click('[data-section-id="traffic"] [role=alert] button');
    assert.deepEqual(retried, ["traffic"], "only the selected section retries");
  });

  // parity: dashboard.sections.refresh
  test("keeps loaded section content visible while refreshing", async function (assert) {
    const startDate = new Date(2026, 6, 18);
    const endDate = new Date(2026, 6, 24);
    const loadedSections = {
      period: "last_7_days",
      startDate,
      endDate,
      sections: [
        {
          id: "reports",
          data: { items: [] },
          loaded: true,
          loading: true,
          error: false,
          stale: true,
          period: "last_30_days",
          startDate,
          endDate,
        },
      ],
      configuration: {
        sections: [{ id: "reports", visible: true }],
      },
    };
    const noop = () => {};

    await render(
      <template>
        <RedesignedAdminDashboard
          @loadedSections={{loadedSections}}
          @loadSection={{noop}}
          @onIgnoreProblem={{noop}}
          @onRefreshProblems={{noop}}
          @problems={{array}}
          @refreshSection={{noop}}
          @reorderSections={{noop}}
          @requestedEndDate={{endDate}}
          @requestedPeriod="last_7_days"
          @requestedStartDate={{startDate}}
          @setCustomDateRange={{noop}}
          @setPeriod={{noop}}
          @toggleSection={{noop}}
        />
      </template>
    );

    assert
      .dom('[data-section-id="reports"]')
      .hasAttribute("aria-busy", "true", "the section is marked as busy");
    assert
      .dom(".db-section-container__loading")
      .hasText("Loading Reports…", "the section shows refresh feedback");
    assert
      .dom(".db-section__header")
      .hasText("Reports", "the loaded section content remains visible");
  });
});
