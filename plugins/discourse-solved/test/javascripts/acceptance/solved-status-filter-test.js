import { currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import dSelect from "discourse/tests/helpers/d-select-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance(
  "Discourse Solved | Status filter | new select controls",
  function (needs) {
    needs.settings({
      allow_solved_on_all_topics: true,
      enable_new_select_controls: true,
      show_filter_by_solved_status: true,
      solved_enabled: true,
    });

    test("filters the topic list by the picked status", async function (assert) {
      const select = ".solved-status-filter.d-select";
      await visit("/latest");

      assert.dSelect(select).hasLabel(i18n("solved.topic_status_filter.all"));
      assert
        .dom(select)
        .hasAria("label", i18n("solved.topic_status_filter.label"));

      await dSelect(select).select("solved");
      assert.strictEqual(currentURL(), "/latest?solved=yes");
      assert
        .dSelect(select)
        .hasLabel(i18n("solved.topic_status_filter.solved"));

      await dSelect(select).select("unsolved");
      assert.strictEqual(currentURL(), "/latest?solved=no");

      await dSelect(select).select("all");
      assert.strictEqual(currentURL(), "/latest");
    });
  }
);
