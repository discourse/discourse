import { getOwner } from "@ember/owner";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import {
  registerUniversalDeprecationHandler,
  unregisterUniversalDeprecationHandler,
} from "discourse/lib/deprecated";
import Site from "discourse/models/site";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { skipCountingDeprecation } from "discourse/tests/helpers/deprecation-counter";
import {
  disableRaiseOnDeprecation,
  enableRaiseOnDeprecation,
} from "discourse/tests/helpers/raise-on-deprecation";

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

  test("asJSON keeps the held categories the site hasn't loaded", function (assert) {
    const site = Site.current();
    site.set("lazy_load_categories", true);
    pretender.get("/categories/find", () => response({ categories: [] }));
    const loaded = site.categories[0].id;
    const store = getOwner(this).lookup("service:store");
    const group = store.createRecord("group", {
      name: "test",
      watching_category_ids: [loaded, 9990],
      tracking_category_ids: [],
      muted_category_ids: [9991],
    });

    const json = group.asJSON();

    assert.deepEqual(json.watching_category_ids, [loaded, 9990]);
    assert.deepEqual(json.muted_category_ids, [9991]);
    assert.deepEqual(json.tracking_category_ids, [-1], "an empty list clears");
    assert.false(
      Object.hasOwn(json, "regular_category_ids"),
      "a list the group doesn't have is left out"
    );
  });
});

module("Unit | Model | group | legacy category getters", function (hooks) {
  setupTest(hooks);

  const ID = "discourse.legacy-select.category-getters";
  const GETTERS = [
    ["watchingCategories", "watching_category_ids"],
    ["trackingCategories", "tracking_category_ids"],
    ["watchingFirstPostCategories", "watching_first_post_category_ids"],
    ["regularCategories", "regular_category_ids"],
    ["mutedCategories", "muted_category_ids"],
  ];

  hooks.beforeEach(function () {
    disableRaiseOnDeprecation();
    sinon.stub(console, "warn");
    this.siteSettings = getOwner(this).lookup("service:site-settings");
    this.messages = [];
    this.record = (message, options) => {
      if (options?.id === ID) {
        this.messages.push(message);
      }
    };
    registerUniversalDeprecationHandler(this.record);
    this.group = getOwner(this).lookup("service:store").createRecord("group", {
      name: "test",
      watching_category_ids: [],
      tracking_category_ids: [],
      watching_first_post_category_ids: [],
      regular_category_ids: [],
      muted_category_ids: [],
    });
  });

  hooks.afterEach(function () {
    unregisterUniversalDeprecationHandler(this.record);
    enableRaiseOnDeprecation();
  });

  test("with the new select controls, each getter is reported once and names its field", function (assert) {
    skipCountingDeprecation(ID);
    this.siteSettings.enable_new_select_controls = true;

    for (const [getter] of GETTERS) {
      this.group.get(getter);
      this.group.get(getter);
    }

    assert.strictEqual(this.messages.length, GETTERS.length);
    GETTERS.forEach(([getter, field], index) => {
      assert.true(
        this.messages[index].includes(`\`Group#${getter}\``),
        `names ${getter}`
      );
      assert.true(
        this.messages[index].includes(`\`${field}\``),
        `points ${getter} to ${field}`
      );
    });
  });

  test("nothing is reported with the flag off", function (assert) {
    this.siteSettings.enable_new_select_controls = false;

    for (const [getter] of GETTERS) {
      this.group.get(getter);
    }

    assert.strictEqual(this.messages.length, 0);
  });

  test("building the save payload with the new select controls reads no getter", function (assert) {
    this.siteSettings.enable_new_select_controls = true;

    this.group.asJSON();

    assert.strictEqual(this.messages.length, 0);
  });
});
