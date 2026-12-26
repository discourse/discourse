import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const PERMALINKS = {
  1: { id: 1, url: "old-topic", topic_id: 280 },
  2: { id: 2, url: "old-post", post_id: 419 },
  4: { id: 4, url: "old-user", user_id: 19 },
  5: { id: 5, url: "old-site", external_url: "https://example.com" },
};

acceptance("Admin - Permalinks", function (needs) {
  const startingData = [
    {
      id: 38,
      url: "c/feature/announcements",
      topic_id: null,
      topic_title: null,
      topic_url: null,
      post_id: null,
      post_url: null,
      post_number: null,
      post_topic_title: null,
      category_id: 67,
      category_name: "announcements",
      category_url: "/c/announcements/67",
      external_url: null,
      tag_id: null,
      tag_name: null,
      tag_url: null,
    },
  ];

  needs.user();
  needs.pretender((server, helper) => {
    server.get("/admin/permalinks.json", (request) => {
      const filter = request.queryParams.filter;
      const result = filter && filter !== "feature" ? [] : startingData;

      return helper.response(200, result);
    });
    server.get("/admin/permalinks/:id", (request) =>
      helper.response({ permalink: PERMALINKS[request.params.id] })
    );
    server.post("/admin/permalinks", () =>
      helper.response(422, { errors: ["Url has already been taken"] })
    );
  });

  test("search permalinks with result", async function (assert) {
    await visit("/admin/config/permalinks");
    await fillIn(".d-filter-controls__input", "feature");

    assert
      .dom(".permalink-results span[title='c/feature/announcements']")
      .exists("permalink is found after search");
  });

  test("search permalinks without results", async function (assert) {
    await visit("/admin/config/permalinks");
    await fillIn(".d-filter-controls__input", "garboogle");

    assert
      .dom(".d-filter-controls__no-results")
      .exists("no results message shown");

    assert
      .dom(".d-filter-controls__input")
      .exists("search input still visible");
  });

  // parity: permalinks.search.reset
  test("resetting the search lists every permalink again", async function (assert) {
    await visit("/admin/config/permalinks");
    await fillIn(".d-filter-controls__input", "garboogle");
    await click(".d-filter-controls__no-results .d-filter-controls__reset");

    assert.dom(".permalink-results tbody tr").exists({ count: 1 });
    assert.dom(".d-filter-controls__input").hasNoValue();
  });

  // parity: permalinks.copy
  test("copies the address of a permalink", async function (assert) {
    const writeText = sinon.stub(navigator.clipboard, "writeText").resolves();
    const toasts = this.owner.lookup("service:toasts");
    const successToast = sinon.spy(toasts.success);
    sinon.replaceGetter(toasts, "success", () => successToast);

    await visit("/admin/config/permalinks");
    await click(".permalink-results .btn-flat");

    assert.true(writeText.calledOnce);
    assert.strictEqual(
      writeText.firstCall.args[0].trim(),
      "c/feature/announcements"
    );
    assert.strictEqual(
      successToast.firstCall.args[0].data.message,
      i18n("admin.permalink.copy_success")
    );
  });

  // parity: permalinks.edit.targets
  // Tags are left out: a field named tagName breaks Ember's development build.
  test("editing shows what the permalink points to", async function (assert) {
    for (const [id, type, field, value] of [
      [1, "topic", "topicId", "280"],
      [2, "post", "postId", "419"],
      [4, "user", "userId", "19"],
      [5, "external_url", "externalUrl", "https://example.com"],
    ]) {
      await visit(`/admin/config/permalinks/${id}`);

      assert.form().field("permalinkType").hasValue(type);
      assert.form().field(field).hasValue(value);
    }
  });

  // parity: permalinks.create.refused
  test("a refused permalink says why and keeps the form", async function (assert) {
    await visit("/admin/config/permalinks/new");
    await fillIn("[name=url]", "c/feature/announcements");
    await fillIn("[name=topicId]", "280");
    await formKit().submit();

    assert.dom(".dialog-body").includesText("Url has already been taken");
    assert.strictEqual(
      currentURL(),
      "/admin/features/tracking-and-seo/permalinks/new"
    );
    assert.form().field("url").hasValue("c/feature/announcements");
  });

  // parity: permalinks.edit.refused
  test("a refused edit says why and keeps the form", async function (assert) {
    pretender.put("/admin/permalinks/1", () =>
      response(422, { errors: ["Url has already been taken"] })
    );
    await visit("/admin/features/tracking-and-seo/permalinks/1");
    await fillIn("[name=url]", "c/feature/announcements");
    await formKit().submit();

    assert.dom(".dialog-body").includesText("Url has already been taken");
    assert.strictEqual(
      currentURL(),
      "/admin/features/tracking-and-seo/permalinks/1"
    );
    assert.form().field("url").hasValue("c/feature/announcements");
  });

  // parity: permalinks.delete.failed
  test("a permalink that can't be deleted stays in the list", async function (assert) {
    pretender.delete("/admin/permalinks/38", () => response(500, {}));
    await visit("/admin/config/permalinks");
    await click(".permalink-menu-trigger");
    await click(".admin-permalink-item__delete");
    await click(".dialog-footer .btn-danger");

    assert.dom(".dialog-body").hasText(i18n("generic_error"));
    assert.dom(".admin-permalink-item__url").exists({ count: 1 });
  });
});
