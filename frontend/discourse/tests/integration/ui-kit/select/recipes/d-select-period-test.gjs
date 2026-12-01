import { tracked } from "@glimmer/tracking";
import { find, focus, render, triggerKeyEvent } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { DSelect } from "discourse/tests/helpers/d-select-helper";
import { fakeTime } from "discourse/tests/helpers/qunit-helpers";
import DSelectPeriod from "discourse/ui-kit/select/recipes/periods/d-select-period";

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
