import { click, fillIn, render, waitUntil } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeaturePermalinks from "discourse/admin/components/admin-feature-permalinks";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const permalink = (id, url) => ({
  id,
  url,
  external_url: "https://example.com",
});

module("Integration | Component | AdminFeaturePermalinks", function (hooks) {
  setupRenderingTest(hooks);

  let permalinks;

  hooks.beforeEach(function () {
    permalinks = [permalink(1, "old-forum"), permalink(2, "old-blog")];
    pretender.get("/admin/permalinks.json", ({ queryParams }) =>
      response(
        permalinks.filter(({ url }) => url.includes(queryParams.filter ?? ""))
      )
    );
  });

  test("lists and filters today's permalinks in the tab", async function (assert) {
    await render(<template><AdminFeaturePermalinks /></template>);

    assert.dom(".admin-permalinks__header-add-permalink").exists();
    assert.dom(".admin-permalink-item").exists({ count: 2 });

    await fillIn(".d-filter-controls__input", "blog");
    await waitUntil(
      () => document.querySelectorAll(".admin-permalink-item").length === 1
    );
    assert.dom(".admin-permalink-item__url").hasText("old-blog");
  });

  test("shows the empty state without permalinks", async function (assert) {
    permalinks = [];

    await render(<template><AdminFeaturePermalinks /></template>);

    assert.dom(".admin-permalinks__add-permalink").exists();
    assert
      .dom(".d-page-subheader")
      .doesNotExist("the empty state owns the add action");
    assert.dom(".d-filter-controls").doesNotExist();
  });

  test("removes a deleted permalink from the list", async function (assert) {
    pretender.delete("/admin/permalinks/1", () => response({}));

    await render(
      <template>
        <AdminFeaturePermalinks />
        <DialogHolder />
      </template>
    );
    await click(".old-forum .permalink-menu-trigger");
    await click(".admin-permalink-item__delete");
    await click(".dialog-footer .btn-danger");

    assert.dom(".admin-permalink-item").exists({ count: 1 });
  });

  test("deleting the last permalink leaves the empty state's add action only", async function (assert) {
    permalinks = [permalink(1, "old-forum")];
    pretender.delete("/admin/permalinks/1", () => response({}));

    await render(
      <template>
        <AdminFeaturePermalinks />
        <DialogHolder />
      </template>
    );
    await click(".old-forum .permalink-menu-trigger");
    await click(".admin-permalink-item__delete");
    await click(".dialog-footer .btn-danger");

    assert.dom(".admin-permalinks__add-permalink").exists();
    assert.dom(".admin-permalinks__header-add-permalink").doesNotExist();
  });
});
