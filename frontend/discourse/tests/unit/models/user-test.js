import { getOwner } from "@ember/owner";
import { settled, waitUntil } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import PreloadStore from "discourse/lib/preload-store";
import Category, { resetCategoryCache } from "discourse/models/category";
import Site from "discourse/models/site";
import User from "discourse/models/user";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";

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
<<<<<<< refs/backport/target
=======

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

  test("save() preserves lazy-loaded watched_category_ids while category batches are still pending", async function (assert) {
    resetCategoryCache();
    const site = Site.current();
    const previousLazyLoad = site.lazy_load_categories;
    site.set("lazy_load_categories", true);

    const watchedIds = Array.from(
      { length: Category.MAX_FIND_IDS + 1 },
      (_, index) => 5000 + index
    );
    let batchRequests = 0;
    let releaseSecondBatch;
    let savedPayload;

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

    pretender.put("/u/eviltrout.json", (request) => {
      savedPayload = parsePostData(request.requestBody);
      return response({ user: {} });
    });

    try {
      const store = getOwner(this).lookup("service:store");
      const user = store.createRecord("user", {
        username: "eviltrout",
        watched_category_ids: watchedIds,
        user_option: { new_topic_duration_minutes: 1440 },
      });

      assert.deepEqual(user.watchedCategories, []);
      await waitUntil(() => releaseSecondBatch);

      user.set("user_option.new_topic_duration_minutes", 60);
      await user.save(["watched_category_ids", "new_topic_duration_minutes"]);

      assert.deepEqual(
        savedPayload["watched_category_ids[]"],
        watchedIds.map(String),
        "preserves all watched category IDs while the second batch is still pending"
      );

      releaseSecondBatch();
      await settled();
      assert.strictEqual(user.watchedCategories.length, watchedIds.length);
    } finally {
      releaseSecondBatch?.();
      site.set("lazy_load_categories", previousLazyLoad);
      resetCategoryCache();
    }
  });

  test("editing watchedCategories while category batches are pending preserves unresolved IDs", async function (assert) {
    resetCategoryCache();
    const site = Site.current();
    const previousLazyLoad = site.lazy_load_categories;
    site.set("lazy_load_categories", true);

    const watchedIds = Array.from(
      { length: Category.MAX_FIND_IDS + 1 },
      (_, index) => 6000 + index
    );
    const extraId = 6999;
    site.updateCategory({
      id: extraId,
      name: "Extra",
      slug: "extra",
    });

    let batchRequests = 0;
    let releaseSecondBatch;
    let savedPayload;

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

    pretender.put("/u/eviltrout.json", (request) => {
      savedPayload = parsePostData(request.requestBody);
      return response({ user: {} });
    });

    try {
      const store = getOwner(this).lookup("service:store");
      const user = store.createRecord("user", {
        username: "eviltrout",
        watched_category_ids: watchedIds,
      });

      assert.deepEqual(user.watchedCategories, []);
      await waitUntil(() => releaseSecondBatch);

      user.set("watchedCategories", [Category.findById(extraId)]);

      releaseSecondBatch();
      await settled();

      await user.save(["watched_category_ids"]);

      assert.deepEqual(
        savedPayload["watched_category_ids[]"]
          .map(Number)
          .sort((a, b) => a - b),
        [...watchedIds, extraId].sort((a, b) => a - b),
        "retains all 26 unresolved watched IDs plus the newly selected category"
      );

      user.set(
        "watchedCategories",
        user.watchedCategories.filter((c) => c.id !== extraId)
      );
      assert.strictEqual(
        user.watched_category_ids.length,
        watchedIds.length,
        "allows removing categories once they have loaded"
      );
      await settled();
    } finally {
      releaseSecondBatch?.();
      site.set("lazy_load_categories", previousLazyLoad);
      resetCategoryCache();
    }
  });
>>>>>>> refs/backport/source
});
