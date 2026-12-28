import { click, fillIn, select, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import stubIntersectionObserver from "discourse/tests/helpers/stub-intersection-observer";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import {
  disableLoadMoreObserver,
  enableLoadMoreObserver,
} from "discourse/ui-kit/d-load-more";
import { i18n } from "discourse-i18n";

const LOGS_URL = "/g/snorlax/manage/logs";
const ACTOR = {
  id: 1,
  username: "Alice",
  avatar_template: "/images/avatar.png",
};
const TARGET = {
  id: 2,
  username: "Bob",
  avatar_template: "/images/avatar.png",
};
const SETTING = {
  action: "change_group_setting",
  subject: "title",
  prev_value: null,
  new_value: "Team Snorlax",
  created_at: "2026-04-01T08:27:46.408Z",
  acting_user: ACTOR,
  target_user: null,
};
const REMOVAL = {
  action: "remove_user_from_group",
  created_at: "2026-04-01T08:27:27.725Z",
  acting_user: ACTOR,
  target_user: TARGET,
};

acceptance("Group logs", function (needs) {
  needs.user();

  let requests;
  needs.pretender((server, helper) => {
    requests = [];
    server.get("/groups/snorlax.json", () =>
      helper.response({
        group: {
          id: 41,
          automatic: false,
          name: "snorlax",
          is_group_user: true,
          is_group_owner: true,
        },
      })
    );
    server.get("/u/search/users", () =>
      helper.response({ users: [ACTOR, TARGET], groups: [] })
    );
    server.get("/groups/snorlax/logs.json", ({ queryParams }) => {
      requests.push(queryParams);
      const action = queryParams["filters[action]"];
      let logs = [SETTING];
      if (action === REMOVAL.action) {
        logs = [REMOVAL];
      } else if (queryParams["filters[subject_contains]"] === "unknown") {
        logs = [];
      }
      return helper.response({
        actions: [SETTING.action, REMOVAL.action],
        logs,
        all_loaded: !action || queryParams.offset === "1",
      });
    });
  });

  test("filters by an action absent from the page and searches for both users", async function (assert) {
    await visit(LOGS_URL);
    assert
      .dom(".group-manage-logs")
      .doesNotIncludeText(TARGET.username, "the target is absent initially");
    await select(".d-filter-controls__dropdown", REMOVAL.action);
    assert
      .dom(".group-manage-logs")
      .includesText(TARGET.username, "loads the selected action");

    const actor = selectKit("#group-logs-acting-user");
    await actor.expand();
    await actor.fillInFilter("Ali");
    await actor.selectRowByValue(ACTOR.username);
    const target = selectKit("#group-logs-target-user");
    await target.expand();
    await target.fillInFilter("Bob");
    await target.selectRowByValue(TARGET.username);

    assert.deepEqual(
      requests.at(-1),
      {
        offset: "0",
        "filters[action]": REMOVAL.action,
        "filters[acting_user]": ACTOR.username,
        "filters[target_user]": TARGET.username,
      },
      "combines the selected action and users"
    );
    await click(".d-filter-controls__reset");
    assert.deepEqual(
      requests.at(-1),
      { offset: "0" },
      "reset removes the action and both users"
    );
  });

  test("searches for both users with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    await visit(LOGS_URL);

    const actor = dSelect("#group-logs-acting-user");
    const target = dSelect("#group-logs-target-user");
    assert
      .dSelect("#group-logs-acting-user")
      .hasAccessibleName(i18n("groups.manage.logs.acting_user"));
    assert
      .dSelect("#group-logs-target-user")
      .hasAccessibleName(i18n("groups.manage.logs.target_user"));

    await actor.search("Ali");
    await actor.select(ACTOR.username);
    await target.search("Bob");
    await target.select(TARGET.username);
    assert.deepEqual(
      requests.at(-1),
      {
        offset: "0",
        "filters[acting_user]": ACTOR.username,
        "filters[target_user]": TARGET.username,
      },
      "filters by both users"
    );

    await actor.clear();
    assert.deepEqual(
      requests.at(-1),
      { offset: "0", "filters[target_user]": TARGET.username },
      "clearing a user drops it from the filters"
    );
  });

  test("includes the whole local end date and can reset an empty search", async function (assert) {
    await visit(LOGS_URL);
    await fillIn(".from .date-picker", "2026-04-01");
    await fillIn(".to .date-picker", "2026-04-01");
    await fillIn(".d-filter-controls__input", "unknown");

    assert.deepEqual(
      requests.at(-1),
      {
        offset: "0",
        "filters[start_date]": moment("2026-04-01").toISOString(),
        "filters[end_date]": moment("2026-04-02").toISOString(),
        "filters[subject_contains]": "unknown",
      },
      "sends local midnight through the next midnight"
    );
    assert
      .dom(".d-filter-controls__no-results")
      .includesText(
        i18n("groups.manage.logs.no_results"),
        "shows a filtered empty state"
      );

    const count = requests.length;
    await click(".d-filter-controls__inputs .d-filter-controls__reset");
    assert.strictEqual(requests.length, count + 1, "reset sends one request");
    assert.dom(".from .date-picker").hasNoValue("clears the dates");
    assert.dom(".d-filter-controls__input").hasNoValue("clears the subject");
    await click(".group-manage-logs button");
    assert
      .dom(".group-manage-logs__details")
      .includesText(SETTING.new_value, "can inspect the new setting");
  });

  test("retains filters when loading more and starts a new search on the first page", async function (assert) {
    enableLoadMoreObserver();
    const observations = stubIntersectionObserver();
    try {
      await visit(LOGS_URL);
      await select(".d-filter-controls__dropdown", REMOVAL.action);
      await observations
        .findLast(({ element }) => element.matches(".load-more-sentinel"))
        .trigger();
      assert.deepEqual(
        requests.at(-1),
        {
          offset: "1",
          "filters[action]": REMOVAL.action,
        },
        "requests the next filtered page"
      );
      assert
        .dom(".group-manage-logs tbody tr")
        .exists({ count: 2 }, "appends the next page");

      await select(".d-filter-controls__dropdown", "all");
      assert.strictEqual(requests.at(-1).offset, "0", "starts over");
      assert
        .dom(".group-manage-logs tbody tr")
        .exists({ count: 1 }, "replaces the previous results");
    } finally {
      disableLoadMoreObserver();
    }
  });
});
