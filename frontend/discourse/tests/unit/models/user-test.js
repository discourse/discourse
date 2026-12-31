import { getOwner } from "@ember/owner";
import { settled } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import {
  registerUniversalDeprecationHandler,
  unregisterUniversalDeprecationHandler,
} from "discourse/lib/deprecated";
import PreloadStore from "discourse/lib/preload-store";
import Site from "discourse/models/site";
import User from "discourse/models/user";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { skipCountingDeprecation } from "discourse/tests/helpers/deprecation-counter";
import {
  disableRaiseOnDeprecation,
  enableRaiseOnDeprecation,
} from "discourse/tests/helpers/raise-on-deprecation";

module("Unit | Model | user", function (hooks) {
  setupTest(hooks);

  test("staff", function (assert) {
    const store = getOwner(this).lookup("service:store");
    const user = store.createRecord("user", { id: 1, username: "eviltrout" });

    assert.strictEqual(user.staff, undefined, "user is not staff");

    user.toggleProperty("moderator");
    assert.true(user.staff, "moderators are staff");

    user.setProperties({ moderator: false, admin: true });
    assert.true(user.staff, "admins are staff");
  });

  test("searchContext", function (assert) {
    const store = getOwner(this).lookup("service:store");
    const user = store.createRecord("user", { id: 1, username: "EvilTrout" });

    assert.deepEqual(
      user.searchContext,
      { type: "user", id: "eviltrout", user },
      "has a search context"
    );
  });

  test("isAllowedToUploadAFile", function (assert) {
    const store = getOwner(this).lookup("service:store");
    const user = store.createRecord("user", { trust_level: 0, admin: true });
    assert.true(
      user.isAllowedToUploadAFile("image"),
      "admin can always upload a file"
    );

    user.setProperties({ admin: false, moderator: true });
    assert.true(
      user.isAllowedToUploadAFile("image"),
      "moderator can always upload a file"
    );
  });

  test("canMangeGroup", function (assert) {
    const store = getOwner(this).lookup("service:store");
    const user = store.createRecord("user", { admin: true });
    const group = store.createRecord("group", { automatic: true });

    group.setProperties({ can_admin_group: true });

    assert.true(
      user.canManageGroup(group),
      "an admin should be able to manage the group"
    );

    user.set("admin", false);
    group.setProperties({ is_group_owner: true });

    assert.true(
      user.canManageGroup(group),
      "a group owner should be able to manage the group"
    );
  });

  test("muted ids", function (assert) {
    const store = getOwner(this).lookup("service:store");
    const user = store.createRecord("user", {
      username: "chuck",
      muted_category_ids: [],
    });

    assert.deepEqual(user.calculateMutedIds(0, 1, "muted_category_ids"), [1]);
    assert.deepEqual(user.calculateMutedIds(1, 1, "muted_category_ids"), []);
  });

  test("createCurrent() guesses timezone if user doesn't have it set", async function (assert) {
    PreloadStore.store("currentUser", {
      username: "eviltrout",
      user_option: { timezone: null },
    });
    const expectedTimezone = "Africa/Casablanca";
    sinon.stub(moment.tz, "guess").returns(expectedTimezone);

    const currentUser = User.createCurrent();

    assert.deepEqual(currentUser.user_option.timezone, expectedTimezone);

    await settled(); // `User` sends a request to save the timezone
  });

  test("createCurrent() doesn't guess timezone if user has it already set", function (assert) {
    const timezone = "Africa/Casablanca";
    PreloadStore.store("currentUser", {
      username: "eviltrout",
      user_option: { timezone },
    });
    const spyMomentGuess = sinon.spy(moment.tz, "guess");

    User.createCurrent();

    assert.false(spyMomentGuess.called);
  });

  test("findByUsername() maps backend timezone to user_option.timezone", async function (assert) {
    const timezone = "Europe/Warsaw";
    PreloadStore.store("user_eviltrout", {
      user: {
        id: 1,
        username: "eviltrout",
        timezone,
      },
    });

    const user = await User.findByUsername("eviltrout");

    assert.strictEqual(user.user_option.timezone, timezone);
  });

  test("subsequent calls to trackStatus and stopTrackingStatus increase and decrease subscribers counter", function (assert) {
    const store = getOwner(this).lookup("service:store");
    const user = store.createRecord("user");
    assert.strictEqual(user.statusManager._subscribersCount, 0);

    user.statusManager.trackStatus();
    assert.strictEqual(user.statusManager._subscribersCount, 1);

    user.statusManager.trackStatus();
    assert.strictEqual(user.statusManager._subscribersCount, 2);

    user.statusManager.stopTrackingStatus();
    assert.strictEqual(user.statusManager._subscribersCount, 1);

    user.statusManager.stopTrackingStatus();
    assert.strictEqual(user.statusManager._subscribersCount, 0);
  });

  test("attempt to stop tracking status if status wasn't tracked doesn't throw", function (assert) {
    assert.expect(0);
    const store = getOwner(this).lookup("service:store");
    const user = store.createRecord("user");
    user.statusManager.stopTrackingStatus();
  });

  test("clears statuses of several users correctly when receiving status updates via appEvents", function (assert) {
    const status1 = {
      description: "user1 status",
      emoji: "mega",
    };
    const status2 = {
      description: "user2 status",
      emoji: "speech_balloon",
    };
    const store = getOwner(this).lookup("service:store");
    const user1 = store.createRecord("user", {
      id: 1,
      status: status1,
    });
    const user2 = store.createRecord("user", { id: 2, status: status2 });
    const appEvents = user1.appEvents;

    try {
      user1.statusManager.trackStatus();
      user2.statusManager.trackStatus();
      assert.strictEqual(user1.status, status1);
      assert.strictEqual(user2.status, status2);

      appEvents.trigger("user-status:changed", { [user1.id]: null });
      assert.strictEqual(user1.status, null);
      assert.strictEqual(user2.status, status2);

      appEvents.trigger("user-status:changed", { [user2.id]: null });
      assert.strictEqual(user1.status, null);
      assert.strictEqual(user2.status, null);
    } finally {
      user1.statusManager.stopTrackingStatus();
      user2.statusManager.stopTrackingStatus();
    }
  });

  test("create() doesn't set internal status tracking fields", function (assert) {
    const store = getOwner(this).lookup("service:store");
    const user = store.createRecord("user", {
      _subscribersCount: 10,
      _clearStatusTimerId: 100,
    });

    assert.false(
      user.hasOwnProperty("_subscribersCount"),
      "_subscribersCount wasn't set"
    );
    assert.false(
      user.hasOwnProperty("_clearStatusTimerId"),
      "_clearStatusTimerId wasn't set"
    );
  });

  test("addEmail does not add duplicate unconfirmed emails", async function (assert) {
    pretender.post("/u/eviltrout/preferences/email", () => response({}));

    const store = getOwner(this).lookup("service:store");
    const user = store.createRecord("user", {
      id: 1,
      username: "eviltrout",
      unconfirmed_emails: ["new@example.com"],
    });

    await user.addEmail("new@example.com");
    assert.deepEqual(user.unconfirmed_emails, ["new@example.com"]);
  });

  test("save() sends the featured topic only when it is named", async function (assert) {
    const bodies = [];
    pretender.put("/u/eviltrout.json", (request) => {
      bodies.push(new URLSearchParams(request.requestBody));
      return response({ user: {} });
    });
    const store = getOwner(this).lookup("service:store");
    const user = store.createRecord("user", {
      id: 1,
      username: "eviltrout",
    });

    user.set("featured_topic_id", 280);
    await user.save();
    await user.save(["bio_raw"]);
    await user.save(["featured_topic_id"]);

    assert.deepEqual(
      bodies.map((body) => body.get("featured_topic_id")),
      [null, null, "280"],
      "a pick waiting on the user goes out only with a save that names it"
    );
  });

  test("save() keeps the held categories the site hasn't loaded", async function (assert) {
    const site = Site.current();
    site.set("lazy_load_categories", true);
    pretender.get("/categories/find", () => response({ categories: [] }));
    let body;
    pretender.put("/u/eviltrout.json", (request) => {
      body = new URLSearchParams(request.requestBody);
      return response({ user: {} });
    });
    const loaded = site.categories[0].id;
    const store = getOwner(this).lookup("service:store");
    const user = store.createRecord("user", {
      id: 1,
      username: "eviltrout",
      watched_category_ids: [loaded, 9990],
      tracked_category_ids: [],
      muted_category_ids: [9991],
    });

    await user.save();

    assert.deepEqual(body.getAll("watched_category_ids[]"), [
      String(loaded),
      "9990",
    ]);
    assert.deepEqual(body.getAll("muted_category_ids[]"), ["9991"]);
    assert.deepEqual(
      body.getAll("tracked_category_ids[]"),
      ["-1"],
      "an empty list clears"
    );
    assert.deepEqual(
      body.getAll("regular_category_ids[]"),
      [],
      "a list the user doesn't have is left out"
    );
    assert.deepEqual(
      user.watched_category_ids,
      [loaded, 9990],
      "the user keeps its ids"
    );
  });

  test("pmPath", function (assert) {
    const store = getOwner(this).lookup("service:store");
    const user = store.createRecord("user", {
      id: 1,
      username: "eviltrout",
      groups: [],
    });
    const topic = store.createRecord("topic", { id: 1, details: {} });

    assert.strictEqual(
      user.pmPath(topic),
      `/u/${user.username_lower}/messages`,
      "user is in no groups and not directly allowed on the topic"
    );

    const group1 = store.createRecord("group", { id: 1, name: "group1" });
    const group2 = store.createRecord("group", { id: 2, name: "group2" });
    topic.details = {
      allowed_users: [user],
      allowed_groups: [group1, group2],
    };
    user.visibleGroups = [group2];

    assert.strictEqual(
      user.pmPath(topic),
      `/u/${user.username_lower}/messages`,
      "user is in one group (not the first one) and allowed on the topic"
    );

    topic.details.allowed_users = [];

    assert.strictEqual(
      user.pmPath(topic),
      `/u/${user.username_lower}/messages/group/${group2.name}`,
      "user is in one group (not the first one) and not allowed on the topic"
    );
  });

  test("userApiKeys", function (assert) {
    const store = getOwner(this).lookup("service:store");
    const user = store.createRecord("user", { user_api_keys: [{ id: 1 }] });

    assert.strictEqual(user.userApiKeys.length, 1, "wraps the serialized keys");

    user.set("user_api_keys", [{ id: 1 }, { id: 2 }]);

    assert.strictEqual(
      user.userApiKeys.length,
      2,
      "follows keys loaded after the first read"
    );
  });
});

module("Unit | Model | user | legacy category getters", function (hooks) {
  setupTest(hooks);

  const ID = "discourse.legacy-select.category-getters";
  const GETTERS = [
    ["mutedCategories", "muted_category_ids"],
    ["regularCategories", "regular_category_ids"],
    ["trackedCategories", "tracked_category_ids"],
    ["watchedCategories", "watched_category_ids"],
    ["watchedFirstPostCategories", "watched_first_post_category_ids"],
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
    this.user = getOwner(this).lookup("service:store").createRecord("user", {
      id: 1,
      username: "eviltrout",
      muted_category_ids: [],
      regular_category_ids: [],
      tracked_category_ids: [],
      watched_category_ids: [],
      watched_first_post_category_ids: [],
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
      this.user.get(getter);
      this.user.get(getter);
    }

    assert.strictEqual(this.messages.length, GETTERS.length);
    GETTERS.forEach(([getter, field], index) => {
      assert.true(
        this.messages[index].includes(`\`User#${getter}\``),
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
      this.user.get(getter);
    }

    assert.strictEqual(this.messages.length, 0);
  });

  test("saving with the new select controls reads no getter", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    pretender.put("/u/eviltrout.json", () => response({ user: {} }));

    await this.user.save();

    assert.strictEqual(this.messages.length, 0);
  });
});
