import { click, currentURL, triggerKeyEvent, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import groupsFixtures from "discourse/tests/fixtures/groups-fixtures";
import dSelect from "discourse/tests/helpers/d-select-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Groups", function () {
  test("Browsing Groups", async function (assert) {
    await visit("/g?username=eviltrout");
    assert.dom(".group-box").exists({ count: 1 }, "displays user's groups");

    await visit("/g");
    assert.dom(".group-box").exists({ count: 2 }, "displays visible groups");
    assert.dom(".group-index-join").exists("shows button to join group");
    assert
      .dom(".group-index-request")
      .exists("shows button to request for group membership");

    await click(".group-index-join");

    assert.dom(".login-fullpage").exists("shows the login page");

    await visit("/g");

    await click("a[href='/g/discourse/members']");
    assert
      .dom(".group-info-name")
      .hasText("Awesome Team", "it displays the group page");

    await click(".group-index-join");
    assert.dom(".login-fullpage").exists("shows the login page");
  });
});

acceptance("Groups with the new select controls", function (needs) {
  const TYPE = ".groups-header-filters-type";

  needs.user();
  needs.settings({ enable_new_select_controls: true });
  needs.pretender((server, helper) => {
    server.get("/groups", () => {
      const json = cloneJSON(groupsFixtures["/groups.json"]);
      json.extras.type_filters = ["my", "public", "close"];
      return helper.response(json);
    });
  });

  test("the group type filter is a static select named by its purpose", async function (assert) {
    await visit("/g");

    assert.dom(TYPE).hasAttribute("role", "combobox");
    assert.dom(TYPE).doesNotHaveClass("--typeahead");
    assert
      .dom(TYPE)
      .hasAttribute("aria-label", i18n("groups.index.group_type"));
    assert.dSelect(TYPE).hasLabel(i18n("groups.index.filter"));

    await dSelect(TYPE).open();
    assert.dSelect(TYPE).hasOptions(["my", "public", "close"]);
    assert
      .dom("[role='option'][data-value='public']")
      .hasText(i18n("groups.index.public_groups"));
  });

  test("picking a type filters the list, and clearing it removes the filter", async function (assert) {
    await visit("/g");
    await dSelect(TYPE).select("public");

    assert.true(currentURL().includes("type=public"), "filters by the type");
    assert.dSelect(TYPE).hasValue("public");

    await click(`${TYPE} .d-select__clear`);
    assert.false(currentURL().includes("type="), "the clear button removes it");

    await dSelect(TYPE).select("close");
    assert.true(currentURL().includes("type=close"), "filters again");
    await triggerKeyEvent(TYPE, "keydown", "Backspace");
    assert.false(currentURL().includes("type="), "Backspace removes it too");
  });
});
