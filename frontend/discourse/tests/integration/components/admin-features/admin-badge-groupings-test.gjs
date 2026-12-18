import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminBadgeGroupings from "discourse/admin/components/admin-badge-groupings";
import DMenus from "discourse/float-kit/components/d-menus";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { moveVia } from "discourse/tests/helpers/ui-kit/reorderable-list-helper";

const grouping = (key) =>
  `.admin-badge-groupings__grouping[data-reorderable-key="${key}"]`;

module("Integration | Component | AdminBadgeGroupings", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.groupings = [
      { id: 1, name: "Getting Started", system: true },
      { id: 5, name: "Other", system: true },
      { id: 6, name: "Custom", system: false },
    ];
    this.badges = [
      { id: 10, name: "Welcome", icon: "certificate", badge_grouping_id: 1 },
      { id: 11, name: "Helper", icon: "certificate", badge_grouping_id: 6 },
    ];
    this.renderEditor = () =>
      render(
        <template>
          <DMenus />
          <AdminBadgeGroupings
            @badges={{this.badges}}
            @groupings={{this.groupings}}
          />
        </template>
      );
  });

  test("lists each grouping with its badges", async function (assert) {
    await this.renderEditor();

    assert.dom(".admin-badge-groupings__grouping").exists({ count: 3 });
    assert
      .dom(`${grouping("grouping-1")} .badge-display-name`)
      .hasText("Welcome");
    assert
      .dom(`${grouping("grouping-6")} .badge-display-name`)
      .hasText("Helper");
    assert
      .dom(`${grouping("grouping-5")} .admin-badge-groupings__empty`)
      .exists();
    assert.dom(".admin-badge-groupings__save").isDisabled();
  });

  test("system groupings can't be renamed or deleted", async function (assert) {
    await this.renderEditor();

    assert
      .dom(`${grouping("grouping-1")} .admin-badge-groupings__rename`)
      .doesNotExist();
    assert
      .dom(`${grouping("grouping-1")} .d-reorderable-list__remove`)
      .doesNotExist();
    assert
      .dom(`${grouping("grouping-6")} .admin-badge-groupings__rename`)
      .exists();
    assert
      .dom(`${grouping("grouping-6")} .d-reorderable-list__remove`)
      .exists();
  });

  test("a badge moved to another grouping is saved after the groupings", async function (assert) {
    pretender.post("/admin/badges/badge_groupings", (request) => {
      assert.step(decodeURIComponent(request.requestBody).replaceAll("+", " "));
      return response({ badge_groupings: this.groupings });
    });
    pretender.put("/admin/badges/11", (request) => {
      assert.step(request.requestBody);
      return response({ badge: {} });
    });
    await this.renderEditor();

    await moveVia("11", "list", grouping("grouping-6"));
    assert
      .dom(`${grouping("grouping-1")} .admin-badge-groupings__badge`)
      .exists({ count: 2 });

    await click(".admin-badge-groupings__save");
    assert.verifySteps([
      "ids[]=1&ids[]=5&ids[]=6&names[]=Getting Started&names[]=Other&names[]=Custom",
      "badge_grouping_id=1",
    ]);
    assert.dom(".admin-badge-groupings__save").isDisabled();
  });

  test("a new grouping is saved with its name", async function (assert) {
    pretender.post("/admin/badges/badge_groupings", (request) => {
      assert.step(decodeURIComponent(request.requestBody).replaceAll("+", " "));
      return response({
        badge_groupings: [...this.groupings, { id: 7, name: "Events" }],
      });
    });
    await this.renderEditor();

    await click(".admin-badge-groupings__add");
    await fillIn(".admin-badge-groupings__name-input", "Events");
    await click(".admin-badge-groupings__save");

    assert.verifySteps([
      "ids[]=1&ids[]=5&ids[]=6&ids[]=-1&names[]=Getting Started&names[]=Other&names[]=Custom&names[]=Events",
    ]);
    assert.dom(".admin-badge-groupings__name-input").doesNotExist();
  });

  test("deleting a grouping moves its badges to Other", async function (assert) {
    await this.renderEditor();

    await click(`${grouping("grouping-6")} .d-reorderable-list__remove`);

    assert.dom(grouping("grouping-6")).doesNotExist();
    assert
      .dom(`${grouping("grouping-5")} .badge-display-name`)
      .hasText("Helper");
    assert.dom(".admin-badge-groupings__save").isEnabled();
  });

  test("a failed save keeps the changes and shows why", async function (assert) {
    pretender.post("/admin/badges/badge_groupings", () =>
      response(422, { errors: ["Name is too long"] })
    );
    await this.renderEditor();

    await click(`${grouping("grouping-6")} .d-reorderable-list__remove`);
    await click(".admin-badge-groupings__save");

    assert
      .dom(".admin-badge-groupings__error")
      .includesText("Name is too long");
    assert.dom(grouping("grouping-6")).doesNotExist();
    assert.dom(".admin-badge-groupings__save").isEnabled();
  });
});
