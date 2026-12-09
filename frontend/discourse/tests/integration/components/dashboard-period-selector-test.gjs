import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import DashboardPeriodSelector from "discourse/admin/components/dashboard-period-selector";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import formKit from "discourse/tests/helpers/form-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

const PERIOD = ".d-select-period";

/** Fills the custom range dialog's dates. */
async function fillRange(start, end) {
  await formKit().field("start").fillIn(start);
  await formKit().field("end").fillIn(end);
}

module(
  "Integration | Component | DashboardPeriodSelector | with the new select controls",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
      this.periods = [];
      this.ranges = [];
      this.setPeriod = (period) => this.periods.push(period);
      this.setCustomDateRange = (start, end) =>
        this.ranges.push([
          moment(start).format("YYYY-MM-DD"),
          moment(end).format("YYYY-MM-DD"),
        ]);
      this.startDate = moment.utc("2026-11-25");
      this.endDate = moment.utc("2026-12-01");
    });

    test("offers the dashboard's periods and a custom range, without the gear button", async function (assert) {
      await render(
        <template>
          <DashboardPeriodSelector
            @endDate={{this.endDate}}
            @period="weekly"
            @setCustomDateRange={{this.setCustomDateRange}}
            @setPeriod={{this.setPeriod}}
            @startDate={{this.startDate}}
          />
        </template>
      );

      assert.dom(".select-kit").doesNotExist();
      assert.dom(".custom-date-range-button").doesNotExist();
      assert.dSelect(PERIOD).hasValue("weekly");

      await dSelect(PERIOD).open();
      assert
        .dSelect(PERIOD)
        .hasOptions(["yearly", "quarterly", "monthly", "weekly", "custom"]);

      await dSelect(PERIOD).select("monthly");
      assert.deepEqual(this.periods, ["monthly"]);
    });

    test("a custom range is picked in the dashboard's dates dialog", async function (assert) {
      await render(
        <template>
          <ModalContainer />
          <DashboardPeriodSelector
            @endDate={{this.endDate}}
            @period="weekly"
            @setCustomDateRange={{this.setCustomDateRange}}
            @setPeriod={{this.setPeriod}}
            @startDate={{this.startDate}}
          />
        </template>
      );

      await dSelect(PERIOD).open();
      await click("[role='option'][data-value='custom']");

      assert
        .dom(".d-modal__title-text")
        .hasText(i18n("admin.dashboard.reports.dates"));
      assert.form().field("start").hasValue("2026-11-25");
      assert.form().field("end").hasValue("2026-12-01");

      await fillRange("2026-11-01", "2026-11-15");
      await click(".d-modal__footer .btn-primary");

      assert.deepEqual(this.ranges, [["2026-11-01", "2026-11-15"]]);
      assert.deepEqual(this.periods, [], "the range sets the period itself");
    });
  }
);
