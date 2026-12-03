import { click, render, triggerKeyEvent } from "@ember/test-helpers";
import { module, test } from "qunit";
import ReviewFilters from "discourse/components/review-filters";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/d-select-helper";
import { i18n } from "discourse-i18n";

const STATUS = ".review-filter-status";
const TYPE = ".review-filter-type";
const SCORE_TYPE = ".review-filter-score-type";
const PRIORITY = ".review-filter-priority";
const SORT_ORDER = ".review-filter-sort-order";

function namedBy(assert, selector, labelId, text) {
  assert
    .dom(
      `${selector}[aria-labelledby~='${labelId}'], ${selector} [aria-labelledby~='${labelId}']`
    )
    .exists(`${selector} is named by its label`);
  assert.dom(`#${labelId}`).hasText(text);
}

module(
  "Integration | Component | ReviewFilters | with the new select controls",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
      this.siteSettings.reviewable_claiming = "disabled";
      this.controller = {
        siteSettings: this.siteSettings,
        filtersExpanded: true,
        statuses: [
          { id: "pending", name: "Pending" },
          { id: "reviewed", name: "Reviewed" },
          { id: "all", name: "All" },
        ],
        allTypes: [
          { id: "ReviewableFlaggedPost", name: "Flagged post" },
          { id: "ReviewableUser", name: "User" },
        ],
        allScoreTypes: [
          { id: 3, name: "Off-Topic" },
          { id: 4, name: "Inappropriate" },
        ],
        priorities: [
          { id: "any", name: "Any" },
          { id: "high", name: "High" },
        ],
        sortOrders: [
          { id: "score", name: "Score" },
          { id: "created_at", name: "Created at" },
        ],
        filterStatus: "pending",
        filterType: "ReviewableUser",
        filterScoreType: "4",
        filterPriority: "any",
        filterSortOrder: "score",
      };
    });

    test("the fixed lists are static selects named by their labels", async function (assert) {
      const controller = this.controller;
      await render(
        <template><ReviewFilters @controller={{controller}} /></template>
      );

      for (const [selector, labelId, key] of [
        [STATUS, "review-filter-status-label", "review.filters.status"],
        [
          PRIORITY,
          "review-filter-priority-label",
          "review.filters.priority.title",
        ],
        [SORT_ORDER, "review-filter-sort-order-label", "review.order_by"],
      ]) {
        assert.dom(selector).hasAttribute("role", "combobox");
        assert.dom(selector).doesNotHaveClass("--typeahead");
        namedBy(assert, selector, labelId, i18n(key));
      }
    });

    test("the type and score type are typeaheads named by their labels", async function (assert) {
      const controller = this.controller;
      await render(
        <template><ReviewFilters @controller={{controller}} /></template>
      );

      assert.dom(TYPE).hasClass("--typeahead");
      namedBy(
        assert,
        TYPE,
        "review-filter-type-label",
        i18n("review.filters.type.title")
      );
      assert.dom(SCORE_TYPE).hasClass("--typeahead");
      namedBy(
        assert,
        SCORE_TYPE,
        "review-filter-score-type-label",
        i18n("review.filters.score_type.title")
      );
    });

    test("the fixed lists hold the controller's values, write picks back and can't be emptied", async function (assert) {
      const controller = this.controller;
      await render(
        <template><ReviewFilters @controller={{controller}} /></template>
      );

      assert.dSelect(STATUS).hasValue("pending");
      assert.dSelect(PRIORITY).hasValue("any");
      assert.dSelect(SORT_ORDER).hasValue("score");
      assert.dom(`${STATUS} .d-select__clear`).doesNotExist();

      await dSelect(STATUS).select("reviewed");
      await dSelect(PRIORITY).select("high");
      await dSelect(SORT_ORDER).select("created_at");

      assert.strictEqual(controller.filterStatus, "reviewed");
      assert.strictEqual(controller.filterPriority, "high");
      assert.strictEqual(controller.filterSortOrder, "created_at");

      await dSelect(STATUS).open();
      assert.dom("[role='option'].--none").doesNotExist("no option empties it");
      await dSelect(STATUS).close();

      for (const selector of [STATUS, PRIORITY, SORT_ORDER]) {
        await triggerKeyEvent(selector, "keydown", "Backspace");
        await triggerKeyEvent(selector, "keydown", "Delete");
      }
      assert.strictEqual(controller.filterStatus, "reviewed", "keys keep it");
      assert.strictEqual(controller.filterPriority, "high", "keys keep it");
      assert.strictEqual(
        controller.filterSortOrder,
        "created_at",
        "keys keep it"
      );
    });

    test("the type and score type hold the controller's values and offer All, which empties them", async function (assert) {
      const controller = this.controller;
      await render(
        <template><ReviewFilters @controller={{controller}} /></template>
      );

      assert.dSelect(TYPE).hasValue("ReviewableUser");
      assert.dSelect(SCORE_TYPE).hasValue("4");

      await dSelect(SCORE_TYPE).select(3);
      assert.strictEqual(controller.filterScoreType, 3, "stores the id");

      await dSelect(TYPE).open();
      assert
        .dom("[role='option'].--none")
        .hasText(i18n("review.filters.type.all"));
      await click("[role='option'].--none");
      assert.strictEqual(controller.filterType, null);

      await dSelect(SCORE_TYPE).open();
      assert
        .dom("[role='option'].--none")
        .hasText(i18n("review.filters.score_type.all"));
      await click("[role='option'].--none");
      assert.strictEqual(controller.filterScoreType, null);
    });
  }
);
