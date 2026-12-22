import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import SolvedNotifications from "discourse/plugins/discourse-solved/discourse/connectors/user-preferences-notifications/solved-notifications";

module("Unit | Component | SolvedNotifications", function (hooks) {
  setupTest(hooks);

  test("renders when any site category enables accepted answers", function (assert) {
    const siteSettings = {
      solved_enabled: true,
      allow_solved_on_all_topics: false,
      enable_solved_tags: "",
    };

    assert.true(
      SolvedNotifications.shouldRender(
        {},
        {
          siteSettings,
          site: {
            categories: [
              { enable_accepted_answers: false },
              { enable_accepted_answers: true },
            ],
          },
        }
      ),
      "renders when a category has enable_accepted_answers true"
    );
    assert.false(
      SolvedNotifications.shouldRender(
        {},
        {
          siteSettings,
          site: { categories: [{ enable_accepted_answers: false }] },
        }
      ),
      "does not render when no category enables accepted answers"
    );
  });
});
