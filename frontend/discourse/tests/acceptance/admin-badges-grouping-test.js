import { findAll, focus, triggerKeyEvent, visit } from "@ember/test-helpers";
import { test } from "qunit";
import dSelect from "discourse/tests/helpers/d-select-helper";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const FIELD = "[data-name='badge_grouping_id'] .d-select";

const BADGE = {
  id: 10,
  name: "Night rider",
  description: "Rode a loop after dark",
  badge_type_id: 3,
  badge_grouping_id: 2,
  enabled: true,
  system: false,
  icon: "bicycle",
};

let savedBodies;

function adminBadgesPayload() {
  return {
    admin_badges: { triggers: {}, protected_system_fields: [] },
    badge_types: [{ id: 3, name: "Bronze" }],
    badge_groupings: [
      { id: 1, name: "Getting Started", position: 0 },
      { id: 2, name: "Community", position: 1 },
      { id: 5, name: "Other", position: 4 },
    ],
    badges: [BADGE],
  };
}

/** The grouping a save sent, whether the body was JSON or form-encoded. */
function savedGrouping(body) {
  let data;
  try {
    data = JSON.parse(body);
  } catch {
    data = Object.fromEntries(new URLSearchParams(body));
  }
  return String(data.badge?.badge_grouping_id ?? data.badge_grouping_id);
}

acceptance("Admin - Badges - Grouping | new select controls", function (needs) {
  needs.user({ admin: true });
  needs.settings({ enable_new_select_controls: true });
  needs.hooks.beforeEach(() => (savedBodies = []));
  needs.pretender((server, helper) => {
    server.get("/admin/badges.json", () =>
      helper.response(adminBadgesPayload())
    );
    server.put("/admin/badges/10", (request) => {
      savedBodies.push(request.requestBody);
      return helper.response({ badge: { ...BADGE, badge_grouping_id: 5 } });
    });
  });

  test("names the grouping field and shows the badge's grouping", async function (assert) {
    await visit("/admin/badges/10");

    assert.dSelect(FIELD).hasValue(2);
    assert
      .dom(FIELD)
      .hasAttribute("role", "combobox")
      .hasAria("label", i18n("admin.badges.badge_grouping"))
      .hasText("Community");
  });

  test("lists the groupings and checks the badge's one", async function (assert) {
    await visit("/admin/badges/10");
    await dSelect(FIELD).open();

    assert.dSelect(FIELD).hasOptions([1, 2, 5]);
    assert.deepEqual(
      findAll("[role='option']").map((row) => row.dataset.name),
      ["Getting Started", "Community", "Other"]
    );
    assert.dSelect(FIELD).hasSelectedOption(2);
  });

  test("saves the picked grouping with the badge", async function (assert) {
    await visit("/admin/badges/10");
    await dSelect(FIELD).select(5);

    assert.dom(FIELD).hasText("Other");

    await formKit().submit();

    assert.strictEqual(savedBodies.length, 1);
    assert.strictEqual(savedGrouping(savedBodies[0]), "5");
  });

  test("keeps the grouping when Backspace is pressed on it", async function (assert) {
    await visit("/admin/badges/10");
    await focus(FIELD);
    await triggerKeyEvent(FIELD, "keydown", "Backspace");

    assert.dSelect(FIELD).hasValue(2);
    assert.dom(FIELD).hasText("Community");
  });
});
