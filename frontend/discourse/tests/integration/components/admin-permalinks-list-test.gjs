import { click, fillIn, render, waitUntil } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminPermalinksList from "discourse/admin/components/admin-permalinks-list";
import Permalink from "discourse/admin/models/permalink";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const permalink = (id, url) => ({
  id,
  url,
  external_url: "https://example.com",
});

module("Integration | Component | AdminPermalinksList", function (hooks) {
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

  test("lists and filters the permalinks", async function (assert) {
    const list = permalinks.map((p) => Permalink.create(p));

    await render(
      <template><AdminPermalinksList @permalinks={{list}} /></template>
    );

    assert.dom(".admin-permalink-item").exists({ count: 2 });

    await fillIn(".d-filter-controls__input", "blog");
    await waitUntil(
      () => document.querySelectorAll(".admin-permalink-item").length === 1
    );
    assert.dom(".admin-permalink-item__url").hasText("old-blog");
  });

  test("shows the empty state without permalinks", async function (assert) {
    const list = [];

    await render(
      <template><AdminPermalinksList @permalinks={{list}} /></template>
    );

    assert.dom(".admin-permalinks__add-permalink").exists();
    assert.dom(".d-filter-controls").doesNotExist();
  });

  test("removes a deleted permalink from the list", async function (assert) {
    pretender.delete("/admin/permalinks/1", () => response({}));
    const list = permalinks.map((p) => Permalink.create(p));

    await render(
      <template>
        <AdminPermalinksList @permalinks={{list}} />
        <DialogHolder />
      </template>
    );
    await click(".old-forum .permalink-menu-trigger");
    await click(".admin-permalink-item__delete");
    await click(".dialog-footer .btn-danger");

    assert.dom(".admin-permalink-item").exists({ count: 1 });
  });
});
