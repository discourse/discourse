import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { parsePostData } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

acceptance("Discourse Patreon | filters", function (needs) {
  let savedRule;

  needs.user({ admin: true });
  needs.settings({ patreon_enabled: true });

  needs.hooks.beforeEach(() => {
    savedRule = null;
  });

  needs.pretender((server, helper) => {
    server.get("/admin/plugins/discourse-patreon.json", () =>
      helper.response({
        id: "discourse-patreon",
        name: "discourse-patreon",
        about: "Test plugin",
        version: "1.0.0",
        enabled: true,
      })
    );

    server.get("/patreon/list.json", () =>
      helper.response({
        filters: {},
        rewards: {
          0: { id: "0", amount_cents: 0, title: "All patrons" },
          4: { id: "4", amount_cents: 500, title: "Bronze" },
          7: { id: "7", amount_cents: 1000, title: "Silver" },
        },
        last_sync_at: null,
      })
    );

    server.get("/groups/search.json", () =>
      helper.response([
        { id: 41, name: "patrons" },
        { id: 42, name: "supporters" },
      ])
    );

    server.post("/patreon/list.json", (request) => {
      savedRule = parsePostData(request.requestBody);
      return helper.response({});
    });
  });

  // parity: plugin-patreon.filters.new
  test("saving a filter sends the group picked in the new filter row", async function (assert) {
    await visit("/admin/plugins/discourse-patreon/filters");

    const groupChooser = selectKit(
      "#patreon .new-filter td:first-child .select-kit"
    );
    await groupChooser.expand();
    await groupChooser.selectRowByValue(42);

    const rewardsChooser = selectKit("#patreon .new-filter .rewards");
    await rewardsChooser.expand();
    await rewardsChooser.selectRowByValue("$5 - Bronze");

    await click("#patreon .new-filter .save");

    assert.strictEqual(
      savedRule?.group_id,
      "42",
      "sends the picked group as group_id"
    );
    assert
      .dom("#patreon tbody tr td:first-child")
      .hasText("supporters", "lists the new filter under the picked group");
  });

  // parity: plugin-patreon.filters.new.rewards
  test("saving a filter sends the rewards picked in the new filter row", async function (assert) {
    await visit("/admin/plugins/discourse-patreon/filters");

    const rewardsChooser = selectKit("#patreon .new-filter .rewards");
    await rewardsChooser.expand();
    await rewardsChooser.selectRowByValue("$5 - Bronze");
    if (!rewardsChooser.isExpanded()) {
      await rewardsChooser.expand();
    }
    await rewardsChooser.selectRowByValue("$10 - Silver");

    await click("#patreon .new-filter .save");

    assert.deepEqual(
      savedRule?.["rewards_ids[]"],
      ["4", "7"],
      "sends the ids of the picked rewards"
    );
    assert
      .dom("#patreon tbody tr td:nth-child(2)")
      .hasText("$5 - Bronze,$10 - Silver", "lists the picked rewards");
  });
});

acceptance("Discourse Patreon | filters list", function (needs) {
  let listResponse, deletedRule, updateRequested;

  needs.user({ admin: true });
  needs.settings({ patreon_enabled: true });

  needs.hooks.beforeEach(() => {
    listResponse = {
      filters: { 41: ["4"] },
      rewards: { 4: { id: "4", amount_cents: 500, title: "Bronze" } },
      last_sync_at: null,
    };
    deletedRule = null;
    updateRequested = false;
  });

  needs.pretender((server, helper) => {
    server.get("/admin/plugins/discourse-patreon.json", () =>
      helper.response({ id: "discourse-patreon", name: "discourse-patreon" })
    );
    server.get("/patreon/list.json", () => helper.response(listResponse));
    server.get("/groups/search.json", () =>
      helper.response([{ id: 41, name: "patrons" }])
    );
    server.delete("/patreon/list.json", (request) => {
      deletedRule = parsePostData(request.requestBody);
      return helper.response({});
    });
    server.post("/patreon/update_data.json", () => {
      updateRequested = true;
      return helper.response({});
    });
  });

  // parity: plugin-patreon.filters.list
  // parity: plugin-patreon.filters.delete
  test("lists filters by group and deletes one", async function (assert) {
    await visit("/admin/plugins/discourse-patreon/filters");

    assert.dom("#patreon tbody tr:not(.new-filter)").exists({ count: 1 });
    assert.dom("#patreon tbody tr td:first-child").hasText("patrons");
    assert.dom("#patreon tbody tr td:nth-child(2)").hasText("$5 - Bronze");

    await click("#patreon tbody tr .delete");

    assert.strictEqual(deletedRule?.group_id, "41", "deletes by group id");
    assert.dom("#patreon tbody tr:not(.new-filter)").doesNotExist();
  });

  // parity: plugin-patreon.filters.update-data
  test("requests a patron data update", async function (assert) {
    await visit("/admin/plugins/discourse-patreon/filters");
    await click("#patreon > .btn");

    assert.true(updateRequested, "posts to update_data");
  });

  // parity: plugin-patreon.filters.unconfigured
  test("links to the settings when the creator tokens are missing", async function (assert) {
    listResponse = { unconfigured: true };

    await visit("/admin/plugins/discourse-patreon/filters");

    assert.dom(".patreon-unconfigured").exists();
    assert.dom("#patreon table").doesNotExist();

    await click(".patreon-unconfigured .btn");
    assert.strictEqual(
      currentURL(),
      "/admin/plugins/discourse-patreon/settings"
    );
  });
});

acceptance(
  "Discourse Patreon | filters with the new select controls",
  function (needs) {
    let savedRule;

    needs.user({ admin: true });
    needs.settings({
      patreon_enabled: true,
      enable_new_select_controls: true,
    });

    needs.hooks.beforeEach(() => {
      savedRule = null;
    });

    needs.pretender((server, helper) => {
      server.get("/admin/plugins/discourse-patreon.json", () =>
        helper.response({
          id: "discourse-patreon",
          name: "discourse-patreon",
          about: "Test plugin",
          version: "1.0.0",
          enabled: true,
        })
      );

      server.get("/patreon/list.json", () =>
        helper.response({
          filters: {},
          rewards: {
            0: { id: "0", amount_cents: 0, title: "All patrons" },
            4: { id: "4", amount_cents: 500, title: "Bronze" },
            7: { id: "7", amount_cents: 1000, title: "Silver" },
          },
          last_sync_at: null,
        })
      );

      server.get("/groups/search.json", () =>
        helper.response([
          { id: 41, name: "patrons" },
          { id: 42, name: "supporters" },
        ])
      );

      server.post("/patreon/list.json", (request) => {
        savedRule = parsePostData(request.requestBody);
        return helper.response({});
      });
    });

    test("saving a filter sends the group and rewards picked in the new filter row", async function (assert) {
      await visit("/admin/plugins/discourse-patreon/filters");

      const group = "#patreon .new-filter .group";
      assert.dSelect(group).hasNoSelection();
      assert.dSelect(group).hasAccessibleName(i18n("patreon.group"));
      assert.dSelect(group).hasPlaceholder(i18n("patreon.select_group"));
      await dSelect(group).select(42);

      const rewards = dSelect("#patreon .new-filter .rewards");
      assert.dSelect(rewards).hasChips([], "a new rule holds no reward");
      assert.dSelect(rewards).hasAccessibleName(i18n("patreon.rewards"));

      await rewards.open();
      assert
        .dSelect(rewards)
        .hasOptionLabels(["$0 - All patrons", "$5 - Bronze", "$10 - Silver"]);
      await rewards.select("$5 - Bronze");
      await rewards.select("$10 - Silver");
      await click("#patreon .new-filter .save");

      assert.strictEqual(
        savedRule?.group_id,
        "42",
        "sends the id of the picked group"
      );
      assert.deepEqual(
        savedRule?.["rewards_ids[]"],
        ["4", "7"],
        "sends the ids of the picked rewards"
      );
      assert.dSelect(group).hasNoSelection("the next rule starts empty");
    });
  }
);
