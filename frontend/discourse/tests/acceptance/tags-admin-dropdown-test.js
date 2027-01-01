import { click, visit } from "@ember/test-helpers";
import { test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";

acceptance("Tags - Admin menu", function (needs) {
  needs.user({ admin: true });
  needs.settings({ tagging_enabled: true });

  async function choose(id) {
    await visit("/tags");
    const menu = selectKit(".tags-admin-dropdown");
    await menu.expand();
    await menu.selectRowByValue(id);
  }

  // parity: tags.admin-menu.delete-unused
  test("names the unused tags before deleting them", async function (assert) {
    pretender.get("/tags/unused", () => response({ tags: ["old", "older"] }));
    pretender.delete("/tags/unused", () => {
      assert.step("deleted");
      return response({});
    });

    await choose("deleteUnusedTags");
    assert.dom(".dialog-body").includesText("old").includesText("older");
    assert.verifySteps([]);

    await click(".dialog-footer .btn-danger");
    assert.verifySteps(["deleted"]);
  });

  // parity: tags.admin-menu.delete-unused.none
  test("says when no tag is unused", async function (assert) {
    pretender.get("/tags/unused", () => response({ tags: [] }));

    await choose("deleteUnusedTags");
    assert.dom(".dialog-body").hasText(i18n("tagging.delete_no_unused_tags"));
  });

  // parity: tags.admin-menu.upload
  test("opens the upload window", async function (assert) {
    await choose("uploadTags");
    assert.dom(".d-modal").includesText(i18n("tagging.upload"));
  });
});
