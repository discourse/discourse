import EmberObject from "@ember/object";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import BadgeTitle from "discourse/components/badge-title";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import selectKit from "discourse/tests/helpers/select-kit-helper";

module("Integration | Component | BadgeTitle", function (hooks) {
  setupRenderingTest(hooks);

  test("badge title", async function (assert) {
    const subject = selectKit();
    const selectableUserBadges = [
      EmberObject.create({
        id: 0,
        badge: { name: "(none)" },
      }),
      EmberObject.create({
        id: 42,
        badge_id: 102,
        badge: { name: "Test" },
      }),
    ];

    pretender.put("/u/eviltrout/preferences/badge_title", () => response({}));

    await render(
      <template>
        <BadgeTitle @selectableUserBadges={{selectableUserBadges}} />
      </template>
    );

    await subject.expand();
    await subject.selectRowByValue(42);
    await click(".btn");

    assert.strictEqual(this.currentUser.title, "Test");
  });

  test("saving the none placeholder clears the title", async function (assert) {
    this.currentUser.set("title", "Test");
    const subject = selectKit();
    const selectableUserBadges = [
      EmberObject.create({
        id: 0,
        badge: { name: "(none)" },
      }),
      EmberObject.create({
        id: 42,
        badge_id: 102,
        badge: { name: "Test" },
      }),
    ];
    const saved = [];

    pretender.put("/u/eviltrout/preferences/badge_title", (request) => {
      saved.push(new URLSearchParams(request.requestBody).get("user_badge_id"));
      return response({});
    });

    await render(
      <template>
        <BadgeTitle @selectableUserBadges={{selectableUserBadges}} />
      </template>
    );

    await subject.expand();
    await subject.selectRowByValue(0);
    await click(".btn");

    assert.deepEqual(saved, ["0"], "no user badge is saved");
    assert.strictEqual(
      this.currentUser.title,
      "",
      "the placeholder's name doesn't become the title"
    );
  });
});
