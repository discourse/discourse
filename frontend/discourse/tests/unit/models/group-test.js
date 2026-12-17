import { getOwner } from "@ember/owner";
import { settled, waitUntil } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import Category, { resetCategoryCache } from "discourse/models/category";
import Site from "discourse/models/site";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Unit | Model | group", function (hooks) {
  setupTest(hooks);

  test("displayName", function (assert) {
    const store = getOwner(this).lookup("service:store");
    const group = store.createRecord("group", {
      name: "test",
      display_name: "donkey",
    });

    assert.strictEqual(
      group.displayName,
      "donkey",
      "it should return the display name"
    );

    group.set("display_name", null);

    assert.strictEqual(
      group.displayName,
      "test",
      "it should return the group's name"
    );
  });

  test("asJSON preserves untouched legacy flair and normalizes valid colors", function (assert) {
    const store = getOwner(this).lookup("service:store");
    const group = store.createRecord("group", {
      id: 10,
      name: "test",
      flair_bg_color: "12345 ",
      flair_color: "12345 ",
      flair_icon: "bars hidden",
    });

    const json = group.asJSON();

    assert.false(Object.hasOwn(json, "flair_icon"));
    assert.false(Object.hasOwn(json, "flair_upload_id"));
    assert.strictEqual(json.flair_bg_color, "12345 ");
    assert.strictEqual(json.flair_color, "12345 ");

    group.setProperties({ flair_type: "image", flair_icon: undefined });
    assert.false(Object.hasOwn(group.asJSON(), "flair_icon"));
    assert.false(Object.hasOwn(group.asJSON(), "flair_upload_id"));

    group.setProperties({ flair_bg_color: "#fff", flair_color: "#33669980" });
    assert.strictEqual(group.asJSON().flair_bg_color, "fff");
    assert.strictEqual(group.asJSON().flair_color, "33669980");
  });

  test("save uses the server flair state", async function (assert) {
    const store = getOwner(this).lookup("service:store");
    const group = store.createRecord("group", {
      id: 10,
      name: "test",
      flair_type: "icon",
      flair_icon: "heart",
      flair_upload_id: 4,
      flair_url: "/uploads/old.png",
      flair_bg_color: "#abc",
    });

    pretender.put("/groups/10", () =>
      response({
        success: "OK",
        flair_url: "heart",
        flair_type: "icon",
        flair_icon: "heart",
        flair_upload_id: null,
        flair_bg_color: "abc",
        flair_color: null,
      })
    );

    await group.save();

    assert.strictEqual(group.flair_url, "heart");
    assert.strictEqual(group.flair_bg_color, "abc");
    assert.strictEqual(group.flair_upload_id, null);

    group.setProperties({ flair_type: "image", flair_upload_id: 8 });
    assert.strictEqual(group.asJSON().flair_icon, null);
    assert.strictEqual(group.asJSON().flair_upload_id, 8);
  });

  test("save keeps an empty flair selection available", async function (assert) {
    const store = getOwner(this).lookup("service:store");
    const group = store.createRecord("group", {
      id: 10,
      name: "test",
      flair_type: "icon",
      flair_icon: null,
    });

    pretender.put("/groups/10", () =>
      response({
        success: "OK",
        flair_url: null,
        flair_type: null,
        flair_icon: null,
        flair_upload_id: null,
        flair_bg_color: null,
        flair_color: null,
      })
    );

    await group.save();

    assert.strictEqual(group.flair_type, "icon");
    assert.strictEqual(group.flair_url, null);
  });

  test("asJSON extracts tag names when tags are objects", function (assert) {
    const store = getOwner(this).lookup("service:store");
    const group = store.createRecord("group", { name: "test" });

    group.set("watching_tags", [
      { id: 1, name: "art", slug: "art" },
      { id: 2, name: "music", slug: "music" },
    ]);
    group.set("tracking_tags", ["books"]);
    group.set("muted_tags", []);

    const json = group.asJSON();

    assert.deepEqual(json.watching_tags, ["art", "music"]);
    assert.deepEqual(json.tracking_tags, ["books"]);
    assert.deepEqual(json.muted_tags, [""]);
  });

  test("asJSON and setters preserve lazy-loaded watching_category_ids while batches are pending", async function (assert) {
    resetCategoryCache();
    const site = Site.current();
    const previousLazyLoad = site.lazy_load_categories;
    site.set("lazy_load_categories", true);

    const watchingIds = Array.from(
      { length: Category.MAX_FIND_IDS + 1 },
      (_, index) => 7000 + index
    );
    const extraId = 7999;
    site.updateCategory({
      id: extraId,
      name: "Extra Group Cat",
      slug: "extra-group-cat",
    });

    let batchRequests = 0;
    let releaseSecondBatch;

    pretender.get("/categories/find", async (request) => {
      batchRequests += 1;
      const requestedIds = request.queryParams.ids.map(Number);

      if (batchRequests === 2) {
        await new Promise((resolve) => (releaseSecondBatch = resolve));
      }

      return response({
        categories: requestedIds.map((id) => ({
          id,
          name: `Category ${id}`,
          slug: `category-${id}`,
        })),
      });
    });

    try {
      const store = getOwner(this).lookup("service:store");
      const group = store.createRecord("group", {
        id: 10,
        name: "test",
        watching_category_ids: watchingIds,
      });

      assert.deepEqual(group.watchingCategories, []);
      await waitUntil(() => releaseSecondBatch);

      assert.deepEqual(
        group.asJSON().watching_category_ids,
        watchingIds,
        "asJSON preserves pending lazy-loaded watching_category_ids"
      );

      group.set("watchingCategories", [Category.findById(extraId)]);

      releaseSecondBatch();
      await settled();

      assert.deepEqual(
        group.asJSON().watching_category_ids.sort((a, b) => a - b),
        [...watchingIds, extraId].sort((a, b) => a - b),
        "retains unresolved watching IDs plus the newly selected category"
      );
      await settled();
    } finally {
      releaseSecondBatch?.();
      site.set("lazy_load_categories", previousLazyLoad);
      resetCategoryCache();
    }
  });
});
