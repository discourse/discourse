import { tracked } from "@glimmer/tracking";
import { hash } from "@ember/helper";
import {
  click,
  find,
  focus,
  render,
  triggerKeyEvent,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { DSelect } from "discourse/tests/helpers/d-select-helper";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { fakeTime } from "discourse/tests/helpers/qunit-helpers";
import DSelectPeriod from "discourse/ui-kit/select/recipes/periods/d-select-period";

const noop = () => {};

/** Fills the custom range dialog's dates. */
async function fillRange(start, end) {
  await formKit().field("start").fillIn(start);
  await formKit().field("end").fillIn(end);
}

/** An element's text with its runs of whitespace collapsed, as it is read out. */
function textOf(element) {
  return element.textContent.replace(/\s+/g, " ").trim();
}

/** The listed option for a period. */
function row(period) {
  return find(`[role='option'][data-value='${period}']`);
}

/** What assistive technology reads for a row: its name, then its description when it has one. */
function readOut(period) {
  const option = row(period);
  const nameId = option.getAttribute("aria-labelledby");
  const descriptionId = option.getAttribute("aria-describedby");
  return {
    name: textOf(nameId ? document.getElementById(nameId) : option),
    description: descriptionId
      ? textOf(document.getElementById(descriptionId))
      : null,
  };
}

module(
  "Integration | ui-kit | select | recipes | DSelectPeriod",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      // Noon keeps the same date in every zone the suite runs in. The clock runs on, so the
      // select's own timers still fire.
      this.clock = fakeTime("2026-12-01T12:00:00", "UTC", true);
    });

    hooks.afterEach(function () {
      this.clock.restore();
    });

    test("period: lists the site's periods, each with the dates it covers", async function (assert) {
      await render(<template><DSelectPeriod @value="monthly" /></template>);
      await new DSelect().open();

      assert
        .dSelect()
        .hasOptions([
          "all",
          "yearly",
          "quarterly",
          "monthly",
          "weekly",
          "daily",
        ]);
      assert.deepEqual(
        ["all", "yearly", "quarterly", "monthly", "weekly", "daily"].map(
          readOut
        ),
        [
          { name: "All time", description: null },
          { name: "Year", description: "Dec 1, 2025 – Dec 1, 2026" },
          { name: "Quarter", description: "Sep 1 – Dec 1" },
          { name: "Month", description: "Nov 1 – Dec 1" },
          { name: "Week", description: "Nov 25 – Dec 1" },
          { name: "Today", description: "December 1st" },
        ],
        "each period is named, and described by the dates it covers"
      );
    });

    test("period: the field is named for filtering and says the held period with its dates", async function (assert) {
      await render(<template><DSelectPeriod @value="weekly" /></template>);

      const trigger = new DSelect().element();
      assert
        .dom(trigger)
        .hasAttribute("role", "combobox")
        .hasAria("label", "Filter by period");
      assert.strictEqual(
        textOf(trigger.querySelector(".d-select__value")),
        "Week Nov 25 – Dec 1"
      );
      assert
        .dom(".d-icon-calendar-days", trigger)
        .hasAttribute("aria-hidden", "true", "a calendar marks it as a period");
    });

    test("period: a full day ends the dates yesterday", async function (assert) {
      await render(
        <template><DSelectPeriod @fullDay={{true}} @value="daily" /></template>
      );
      await new DSelect().open();

      assert.strictEqual(readOut("daily").description, "November 30th");
      assert.strictEqual(readOut("weekly").description, "Nov 23 – Nov 30");
    });

    test("period: a choice without a date of its own is named alone", async function (assert) {
      await render(
        <template>
          <DSelectPeriod @showDates={{false}} @value="weekly" />
        </template>
      );

      assert.strictEqual(
        textOf(new DSelect().element().querySelector(".d-select__value")),
        "Week"
      );
      assert
        .dom(".d-select__trigger .d-icon-calendar-days")
        .doesNotExist("without dates it is a plain choice");

      await new DSelect().open();

      assert.deepEqual(readOut("monthly"), {
        name: "Month",
        description: null,
      });
    });

    test("period: hands back the picked period and checks it", async function (assert) {
      const value = tracked("monthly");
      const changes = [];
      const onChange = (period) => {
        changes.push(period);
        value.value = period;
      };

      await render(
        <template>
          <DSelectPeriod @onChange={{onChange}} @value={{value.value}} />
        </template>
      );
      const select = new DSelect();
      await select.open();
      await select.select("yearly");

      assert.deepEqual(changes, ["yearly"]);

      await select.open();
      assert
        .dom(".d-select__option-selected-icon.d-icon-check", row("yearly"))
        .exists("the held period is checked");
    });

    test("period: a divider sets all time apart from the periods with dates", async function (assert) {
      await render(
        <template>
          <DSelectPeriod @onCustomRange={{noop}} @value="monthly" />
        </template>
      );
      await new DSelect().open();

      assert.deepEqual(
        [
          ...document.querySelectorAll("[role='option'], .d-select__divider"),
        ].map((element) => element.dataset.value ?? "divider"),
        [
          "all",
          "divider",
          "yearly",
          "quarterly",
          "monthly",
          "weekly",
          "daily",
          "divider",
          "custom",
        ]
      );
    });

    test("period: lists only the periods it is given", async function (assert) {
      const periods = ["yearly", "quarterly", "monthly", "weekly"];

      await render(
        <template>
          <DSelectPeriod @periods={{periods}} @value="weekly" />
        </template>
      );
      await new DSelect().open();

      assert.dSelect().hasOptions(periods);
    });

    test("period: a custom range is picked in a dialog opened from a row after the periods", async function (assert) {
      const periods = ["monthly", "weekly"];
      const changes = [];
      const onChange = (period) => changes.push(period);
      const ranges = [];
      const onCustomRange = (start, end) =>
        ranges.push([start.format("YYYY-MM-DD"), end.format("YYYY-MM-DD")]);

      await render(
        <template>
          <ModalContainer />
          <DSelectPeriod
            @onChange={{onChange}}
            @onCustomRange={{onCustomRange}}
            @periods={{periods}}
            @value="weekly"
          />
        </template>
      );
      const select = new DSelect();
      await select.open();

      assert.dSelect().hasOptions(["monthly", "weekly", "custom"]);
      assert.deepEqual(
        readOut("custom"),
        { name: "Custom…", description: null },
        "without a held range the row has no dates"
      );

      await click(row("custom"));

      assert.dom("[role='listbox']").doesNotExist("the list closes");
      assert.dom(".d-modal__title-text").hasText("Custom date range");
      assert.form().field("start").hasTitle("From");
      assert.form().field("end").hasTitle("To");
      assert
        .form()
        .field("start")
        .hasValue("2026-11-25", "the dialog starts from the held period");
      assert.form().field("end").hasValue("2026-12-01");

      await fillRange("2026-11-01", "2026-11-15");
      await click(".d-modal__footer .btn-primary");

      assert.deepEqual(ranges, [["2026-11-01", "2026-11-15"]]);
      assert.deepEqual(changes, [], "the period is the caller's to set");
      assert.dom(".d-modal").doesNotExist("applying closes the dialog");
    });

    test("period: a held custom range shows its dates on the trigger, on its row and in its dialog", async function (assert) {
      const periods = ["monthly", "weekly"];
      const onCustomRange = () => {};

      await render(
        <template>
          <ModalContainer />
          <DSelectPeriod
            @endDate="2026-11-15"
            @onCustomRange={{onCustomRange}}
            @periods={{periods}}
            @startDate="2026-11-01"
            @texts={{hash customRangeTitle="Dates (UTC)"}}
            @value="custom"
          />
        </template>
      );
      const select = new DSelect();

      assert.strictEqual(
        textOf(select.element().querySelector(".d-select__value")),
        "Custom Nov 1, 2026 – Nov 15, 2026"
      );

      await select.open();
      assert.deepEqual(readOut("custom"), {
        name: "Custom",
        description: "Nov 1, 2026 – Nov 15, 2026",
      });
      assert
        .dom(".d-select__option-selected-icon.d-icon-check", row("custom"))
        .exists("the held range is checked like a held period");

      await click(row("custom"));
      assert.dom(".d-modal__title-text").hasText("Dates (UTC)");
      assert.dom(".d-modal__footer .btn-primary").hasText("Apply");
      assert.form().field("start").hasValue("2026-11-01");
      assert.form().field("end").hasValue("2026-11-15");
    });

    test("period: a custom range can't end before it starts", async function (assert) {
      const ranges = [];
      const onCustomRange = (start, end) => ranges.push([start, end]);

      await render(
        <template>
          <ModalContainer />
          <DSelectPeriod @onCustomRange={{onCustomRange}} @value="weekly" />
        </template>
      );
      const select = new DSelect();
      await select.open();
      await click(row("custom"));

      await fillRange("2026-11-20", "2026-11-10");
      await click(".d-modal__footer .btn-primary");

      assert
        .form()
        .field("end")
        .hasError("The end date can’t be before the start date.");
      assert.deepEqual(ranges, [], "nothing is applied");
      assert.dom(".d-modal").exists("the dialog stays open");
    });

    test("period: always holds a period", async function (assert) {
      const changes = [];
      const onChange = (period) => changes.push(period);

      await render(
        <template>
          <DSelectPeriod @onChange={{onChange}} @value="monthly" />
        </template>
      );
      const select = new DSelect();

      assert
        .dom(".d-select__value", select.element())
        .includesText("Month", "the period is held");
      assert
        .dom(".d-select__clear", select.element())
        .doesNotExist("there is no clear button");

      await focus(select.element());
      await triggerKeyEvent(select.element(), "keydown", "Backspace");

      assert.deepEqual(changes, [], "Backspace keeps the period");
    });
  }
);
