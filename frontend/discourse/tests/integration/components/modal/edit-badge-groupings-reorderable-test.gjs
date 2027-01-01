import { getOwner } from "@ember/owner";
import { click, findAll, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import EditBadgeGroupings from "discourse/admin/components/modal/edit-badge-groupings-reorderable";
import ModalContainer from "discourse/components/modal-container";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import DMenus from "discourse/float-kit/components/d-menus";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

const SAVE_URL = "/admin/badges/badge_groupings";

module(
  "Integration | Component | Modal | EditBadgeGroupings",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(async function (assert) {
      await render(
        <template><ModalContainer /><DMenus /><DialogHolder /></template>
      );
      getOwner(this)
        .lookup("service:modal")
        .show(EditBadgeGroupings, {
          model: {
            badgeGroupings: [
              { id: 1, name: "Getting Started", system: true },
              { id: 9, name: "Gardening", system: false },
            ],
            updateGroupings: () => assert.step("list updated"),
          },
        });
      await settled();
    });

    const listed = () =>
      findAll(".badge-grouping").map((row) => row.textContent.trim());

    // parity: badges.groupings.remove
    test("removes a custom grouping once saved", async function (assert) {
      pretender.post(SAVE_URL, ({ requestBody }) => {
        assert.step(`save ${new URLSearchParams(requestBody).getAll("ids[]")}`);
        return response({
          badge_groupings: [{ id: 1, name: "Getting Started" }],
        });
      });
      assert
        .dom(".d-reorderable-list__remove")
        .exists({ count: 1 }, "a built-in grouping can't be removed");

      await click(".d-reorderable-list__remove");
      assert.deepEqual(listed(), ["Getting Started"]);
      assert.verifySteps([], "nothing is saved yet");

      await click(".badge-groupings__save");
      assert.verifySteps(["save 1", "list updated"]);
      assert.dom(".badge-groupings-modal").doesNotExist();
    });

    // parity: badges.groupings.save-failed
    test("stays open with the changes when saving fails", async function (assert) {
      pretender.post(SAVE_URL, () => response(500, {}));

      await click(".d-reorderable-list__remove");
      await click(".badge-groupings__save");

      assert.dom(".dialog-body").hasText(i18n("generic_error"));
      assert.deepEqual(listed(), ["Getting Started"]);
      assert.verifySteps([]);
    });
  }
);
