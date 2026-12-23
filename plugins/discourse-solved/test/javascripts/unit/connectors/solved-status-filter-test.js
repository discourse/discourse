import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import SolvedStatusFilter from "discourse/plugins/discourse-solved/discourse/connectors/bread-crumbs-right/solved-status-filter";

module("Unit | Component | SolvedStatusFilter", function (hooks) {
  setupTest(hooks);

  test("renders based on category enable_accepted_answers", function (assert) {
    const context = {
      siteSettings: {
        show_filter_by_solved_status: true,
        allow_solved_on_all_topics: false,
      },
    };

    assert.true(
      SolvedStatusFilter.shouldRender(
        { currentCategory: { enable_accepted_answers: true } },
        context,
        this.owner
      ),
      "renders when enable_accepted_answers is true"
    );
    assert.false(
      SolvedStatusFilter.shouldRender(
        { currentCategory: { enable_accepted_answers: false } },
        context,
        this.owner
      ),
      "does not render when enable_accepted_answers is false"
    );
  });
});
