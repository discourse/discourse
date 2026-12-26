import { click, findAll, select, visit } from "@ember/test-helpers";
import { test } from "qunit";
import {
  acceptance,
  fakeTime,
  loggedInUser,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

acceptance("Topic - Set Slow Mode", function (needs) {
  let clock = null;
  let lastSlowModeRequest = null;

  needs.user();
  needs.pretender((server, helper) => {
    server.put("/t/280/slow_mode", (request) => {
      lastSlowModeRequest = request.requestBody;
      return helper.response({
        slow_mode_seconds: 3600,
        slow_mode_enabled_until: null,
        slow_mode_allowed_groups: [{ id: 11, name: "trust_level_1" }],
        slow_mode_notice: "<p>Please stay calm.</p>",
        slow_mode_notice_raw: "Please stay calm.",
        slow_mode_restricted: false,
        can_create_post: true,
      });
    });
  });

  needs.hooks.beforeEach(() => {
    lastSlowModeRequest = null;
    const timezone = loggedInUser().user_option.timezone;
    clock = fakeTime("2100-05-03T08:00:00", timezone, true); // Monday morning
  });

  needs.hooks.afterEach(() => {
    clock.restore();
  });

  test("shows timeframe options, toggles groups and notice, and submits slow mode settings", async function (assert) {
    updateCurrentUser({ moderator: true });
    await visit("/t/internationalization-localization");
    await click(".toggle-admin-menu");
    await click(".topic-admin-slow-mode button");

    const options = findAll('select[name="ends"] option').map((x) =>
      x.textContent.trim()
    );

    const expected = [
      i18n("topic.slow_mode_update.ends_options.never"),
      i18n("topic.slow_mode_update.ends_options.later_today"),
      i18n("topic.slow_mode_update.ends_options.tomorrow"),
      i18n("topic.slow_mode_update.ends_options.two_days"),
      i18n("topic.slow_mode_update.ends_options.next_week"),
      i18n("topic.slow_mode_update.ends_options.two_weeks"),
      i18n("topic.slow_mode_update.ends_options.next_month"),
      i18n("topic.slow_mode_update.ends_options.custom"),
    ];

    assert.deepEqual(options, expected, "ends options are correct");
    assert
      .dom(".slow-mode-modal__hint")
      .hasText(i18n("topic.slow_mode_update.ends_never_help"));

    await select('select[name="ends"]', "tomorrow");
    assert
      .dom(".slow-mode-modal__hint")
      .includesText("Turns off", "updates help text for selected timeframe");

    await select('select[name="ends"]', "never");
    await click(".slow-mode-modal__limit-groups-toggle");

    const groupsChooser = selectKit(".slow-mode-modal .group-chooser");
    await groupsChooser.expand();
    await groupsChooser.selectRowByValue(11);

    await click(".slow-mode-modal__submit");

    assert.true(
      lastSlowModeRequest.includes("seconds=3600"),
      "sends default 1 hour seconds"
    );
    assert.true(
      lastSlowModeRequest.includes("allowed_group_ids%5B%5D=11"),
      "sends selected allowed group id"
    );
    assert
      .dom(".slow-mode-notice")
      .exists("updates topic view with returned banner immediately");
  });

  test("limits replies to the picked groups with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    updateCurrentUser({ moderator: true });
    await visit("/t/internationalization-localization");
    await click(".toggle-admin-menu");
    await click(".topic-admin-slow-mode button");
    await click(".slow-mode-modal__limit-groups-toggle");

    const groups = dSelect(".slow-mode-modal__reveal .d-select");
    assert
      .dSelect(".slow-mode-modal__reveal .d-select")
      .hasAccessibleName(i18n("topic.slow_mode_update.limit_groups_title"));

    await groups.open();
    assert
      .dSelect(".slow-mode-modal__reveal .d-select")
      .hasOption(11)
      .hasNoOption(0, "everyone can't be limited to")
      .hasNoOption(4, "nor anonymous users")
      .hasNoOption(5, "nor logged in users");

    await groups.select(11);
    await click(".slow-mode-modal__submit");

    assert.true(
      lastSlowModeRequest.includes("allowed_group_ids%5B%5D=11"),
      "sends selected allowed group id"
    );
  });
});
