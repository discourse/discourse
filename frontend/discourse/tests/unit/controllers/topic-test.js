import { createCache, getValue } from "@glimmer/tracking/primitives/cache";
import EmberObject from "@ember/object";
import { getOwner } from "@ember/owner";
import { settled } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import { removeValueFromArray } from "discourse/lib/array-tools";
import { forceMobile } from "discourse/lib/mobile";
import { registerOptimisticPostUpdate } from "discourse/lib/optimistic-post-updates";
import { withPluginApi } from "discourse/lib/plugin-api";
import DiscourseURL from "discourse/lib/url";
import { Placeholder } from "discourse/models/post-stream";
import pretender, {
  response,
  TOO_MANY_REQUESTS,
} from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

function topicWithStream(streamDetails) {
  const topic = this.store.createRecord("topic");
  topic.postStream.setProperties(streamDetails);
  return topic;
}

module("Unit | Controller | topic", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.store = getOwner(this).lookup("service:store");
  });

  test("share follow-up PM refreshes visibility-aware recipients", async function (assert) {
    const controller = getOwner(this).lookup("controller:topic");
    const model = this.store.createRecord("topic", {
      id: 1,
      archetype: "private_message",
      title: "Original message",
    });
    model.details.updateFromJson({
      allowed_users: [{ id: 2, username: "removed" }],
      allowed_groups: [],
      reply_direct_usernames: ["removed"],
    });
    controller.set("model", model);
    sinon
      .stub(controller.quoteState, "markdown")
      .resolves({ markdown: "", opts: {} });
    const reload = sinon.stub(model, "reload").callsFake(async () => {
      model.details.updateFromJson({
        allowed_users: [
          { id: 3, username: "direct" },
          { id: 4, username: "overlapping" },
        ],
        allowed_groups: [{ id: 5, name: "team" }],
        reply_direct_usernames: ["direct"],
      });
    });
    const open = sinon.stub().resolves();
    controller.set("composer", {
      open,
      model: { prependText() {} },
    });

    await controller.replyAsNewTopic({ topic: model, url: "/t/1/1" });

    assert.true(reload.calledOnce);
    assert.strictEqual(open.firstCall.args[0].recipients, "direct,team");
    assert.deepEqual(
      model.details.allowed_users.map((user) => user.username),
      ["direct", "overlapping"],
      "all direct grants remain in the participant map"
    );
  });

  test("share follow-up PM aborts when leaving the source during recipient refresh", async function (assert) {
    const controller = getOwner(this).lookup("controller:topic");
    const topic = this.store.createRecord("topic", {
      id: 1,
      archetype: "private_message",
      title: "Original message",
    });
    topic.details.updateFromJson({ allowed_users: [], allowed_groups: [] });
    controller.set("model", topic);
    sinon
      .stub(controller.quoteState, "markdown")
      .resolves({ markdown: "", opts: {} });
    let finishReload;
    const reload = sinon
      .stub(topic, "reload")
      .returns(new Promise((resolve) => (finishReload = resolve)));
    const open = sinon.stub().resolves();
    controller.set("composer", { open });

    const reply = controller.replyAsNewTopic({ topic, url: "/t/1/1" });
    await Promise.resolve();
    assert.true(
      reload.calledOnce,
      "recipient refresh is pending before navigation"
    );
    controller.set("model", null);
    finishReload();
    await reply;

    assert.true(
      open.notCalled,
      "does not open a composer for the abandoned topic"
    );
  });

  test("removing a direct recipient requires confirmation without group membership information", async function (assert) {
    const controller = getOwner(this).lookup("controller:topic");
    const model = this.store.createRecord("topic", { id: 1 });
    controller.setProperties({ model, currentUser: { id: 1 } });
    const user = { id: 2, username: "recipient" };
    const removeAllowedUser = sinon
      .stub(model.details, "removeAllowedUser")
      .resolves();
    const confirm = sinon.stub(controller.dialog, "yesNoConfirm");
    confirm.onFirstCall().resolves(false);
    confirm.onSecondCall().resolves(true);

    await controller.removeAllowedUser(user);

    assert.true(
      confirm.calledOnceWith({
        message: i18n("private_message_info.remove_direct_invitation", {
          name: "recipient",
        }),
      }),
      "the warning does not depend on knowing any group memberships"
    );
    assert.false(
      removeAllowedUser.called,
      "cancelling preserves the invitation"
    );

    await controller.removeAllowedUser(user);

    assert.true(removeAllowedUser.calledOnceWith(user));
  });

  test("recipient confirmation cannot remove an invitation from another topic", async function (assert) {
    const controller = getOwner(this).lookup("controller:topic");
    const original = this.store.createRecord("topic", { id: 1 });
    const next = this.store.createRecord("topic", { id: 2 });
    controller.setProperties({ model: original, currentUser: { id: 1 } });
    const originalRemoval = sinon
      .stub(original.details, "removeAllowedUser")
      .resolves();
    const nextRemoval = sinon
      .stub(next.details, "removeAllowedUser")
      .resolves();
    let confirm;
    sinon.stub(controller.dialog, "yesNoConfirm").returns(
      new Promise((resolve) => {
        confirm = resolve;
      })
    );

    const removal = controller.removeAllowedUser({
      id: 2,
      username: "recipient",
    });
    controller.set("model", next);
    confirm(true);
    await removal;

    assert.false(originalRemoval.called);
    assert.false(nextRemoval.called);
  });

  test("recipient removal refreshes participants when group access remains in either topic view", async function (assert) {
    const controller = getOwner(this).lookup("controller:topic");
    const model = this.store.createRecord("topic", { id: 1 });
    controller.setProperties({ model, currentUser: { id: 2 } });
    const transition = sinon.stub(controller.router, "transitionTo");
    let refreshes = 0;
    pretender.get("/t/1", () => {
      refreshes++;
      return response({
        details: {
          allowed_users: [{ id: 3, username: "sender" }],
          allowed_groups: [{ id: 5, name: "invited_group" }],
        },
      });
    });

    for (const nested of [false, true]) {
      model.set("is_nested_view", nested);
      model.details.updateFromJson({
        allowed_users: [
          { id: 2, username: "recipient" },
          { id: 3, username: "sender" },
        ],
        allowed_groups: [],
      });
      transition.resetHistory();
      refreshes = 0;
      controller.onMessage({ type: "remove_allowed_user", access_lost: false });
      await settled();
      assert.strictEqual(
        refreshes,
        1,
        "participant details are fetched from the server"
      );
      assert.deepEqual(
        model.details.allowed_groups.map((group) => group.id),
        [5],
        "the newly invited visible group appears in the participant map"
      );
      assert.false(
        transition.called,
        "retained access does not interrupt the topic view"
      );
      assert.deepEqual(
        model.details.allowed_users.map((user) => user.id),
        [3],
        "the removed direct invitation disappears while other recipients remain"
      );
      controller.onMessage({ type: "remove_allowed_user", access_lost: false });
      await settled();
      assert.strictEqual(
        model.details.allowed_users.length,
        1,
        "duplicate events are harmless"
      );
      const recipients = createCache(() =>
        model.details.allowed_users.map((user) => user.id)
      );
      assert.deepEqual(getValue(recipients), [3]);
      model.details.allowed_users.push({ id: 4, username: "new_recipient" });
      assert.deepEqual(
        getValue(recipients),
        [3, 4],
        "subsequent invitations invalidate the recipient list in either view"
      );
      controller.onMessage({ type: "remove_allowed_user", access_lost: true });
      assert.strictEqual(
        refreshes,
        2,
        "access loss does not fetch topic details"
      );
      assert.true(
        transition.calledOnceWith("userPrivateMessages", controller.currentUser)
      );
    }
  });

  test("self-removal warns about group access and redirects only on access loss", async function (assert) {
    const controller = getOwner(this).lookup("controller:topic");
    const model = this.store.createRecord("topic", { id: 1 });
    const user = { id: 2, username: "recipient" };
    controller.setProperties({ model, currentUser: user });
    const confirm = sinon
      .stub(controller.dialog, "yesNoConfirm")
      .resolves(true);
    const removal = sinon.stub(model.details, "removeAllowedUser");
    removal.onFirstCall().resolves(false);
    removal.onSecondCall().resolves(true);
    const transition = sinon.stub(controller.router, "transitionTo");

    await controller.removeAllowedUser(user);

    assert.true(
      confirm.calledWith({
        message: i18n("private_message_info.remove_your_direct_invitation"),
      })
    );
    assert.false(
      transition.called,
      "group access keeps the recipient on the topic"
    );

    await controller.removeAllowedUser(user);

    assert.true(transition.calledOnceWith("userPrivateMessages", user));
  });

  test("jumpToIndex on mega topics routes to the post number and keeps filters", function (assert) {
    const controller = getOwner(this).lookup("controller:topic");
    const model = topicWithStream.call(this, { isMegaTopic: true });
    controller.setProperties({ model });
    const routeTo = sinon.stub(DiscourseURL, "routeTo");

    controller.jumpToIndex(9999);

    assert.true(
      routeTo.calledOnceWith(model.urlForPostNumber(9999), { keepFilter: true })
    );
  });

  test("revised messages skip only the originating optimistic refresh", function (assert) {
    const controller = getOwner(this).lookup("controller:topic");
    const model = this.store.createRecord("topic", { id: 1 });
    controller.setProperties({ model });
    const triggerChangedPost = sinon
      .stub(model.postStream, "triggerChangedPost")
      .resolves();
    registerOptimisticPostUpdate("originating-mutation");

    controller.onMessage({
      id: 1,
      preserve_cooked_token: "originating-mutation",
      type: "revised",
      updated_at: "2026-08-31T00:00:00.000Z",
    });
    assert.false(
      triggerChangedPost.called,
      "the originating event preserves the optimistic DOM"
    );

    controller.onMessage({
      id: 1,
      type: "revised",
      updated_at: "2026-08-31T00:00:01.000Z",
    });
    assert.true(
      triggerChangedPost.calledOnceWith(1, "2026-08-31T00:00:01.000Z"),
      "another event refreshes the post"
    );
  });

  test("editTopic", function (assert) {
    const controller = getOwner(this).lookup("controller:topic");
    const model = this.store.createRecord("topic", { category_id: 1 });
    controller.setProperties({ model });
    assert.false(controller.editingTopic, "we are not editing by default");

    controller.set("model.details.can_edit", false);
    controller.editTopic();

    assert.false(
      controller.editingTopic,
      "calling editTopic doesn't enable editing unless the user can edit"
    );

    controller.set("model.details.can_edit", true);
    controller.editTopic();

    assert.true(
      controller.editingTopic,
      "calling editTopic enables editing if the user can edit"
    );
    assert.strictEqual(controller.buffered.category_id, 1);

    controller.buffered.category_id = 2;
    controller.send("cancelEditingTopic");

    assert.false(
      controller.editingTopic,
      "cancelling edit mode reverts the property value"
    );
    assert.strictEqual(
      controller.buffered.category_id,
      1,
      "cancelling edit mode discards buffered changes"
    );
  });

  test("deleteTopic", function (assert) {
    const model = this.store.createRecord("topic");
    let destroyed = false;
    let modalDisplayed = false;
    model.destroy = async () => (destroyed = true);

    const siteSettings = getOwner(this).lookup("service:site-settings");
    siteSettings.min_topic_views_for_delete_confirm = 5;

    const controller = getOwner(this).lookup("controller:topic");
    controller.setProperties({
      model,
      deleteTopicModal: () => (modalDisplayed = true),
    });

    model.set("views", 10000);
    controller.send("deleteTopic");
    assert.false(destroyed, "don't destroy popular topic");
    assert.true(modalDisplayed, "display confirmation modal for popular topic");

    model.set("views", 3);
    controller.send("deleteTopic");
    assert.true(destroyed, "destroy not popular topic");
  });

  test("deleteTopic permanentDelete", function (assert) {
    const opts = { force_destroy: true };
    const model = this.store.createRecord("topic");
    const siteSettings = this.owner.lookup("service:site-settings");
    siteSettings.min_topic_views_for_delete_confirm = 5;

    const controller = this.owner.lookup("controller:topic");
    controller.setProperties({ model });
    model.set("views", 100);

    const stub = sinon.stub(model, "destroy");
    controller.send("deleteTopic", { force_destroy: true });

    assert.deepEqual(
      stub.getCall(0).args[1],
      opts,
      "does not show delete confirm permanently deleting, passes opts to model action"
      // permanent delete happens after first delete, no need to show modal again
    );
  });

  test("toggleMultiSelect", async function (assert) {
    const model = this.store.createRecord("topic");
    const controller = getOwner(this).lookup("controller:topic");
    controller.setProperties({ model });

    assert.false(
      controller.multiSelect,
      "multi selection mode is disabled by default"
    );

    controller.selectedPostIds.push(1);
    assert.strictEqual(controller.selectedPostIds.length, 1);

    controller.send("toggleMultiSelect");
    await settled();

    assert.true(
      controller.multiSelect,
      "calling 'toggleMultiSelect' once enables multi selection mode"
    );
    assert.strictEqual(
      controller.selectedPostIds.length,
      0,
      "toggling 'multiSelect' clears 'selectedPostIds'"
    );

    controller.selectedPostIds.push(2);
    assert.strictEqual(controller.selectedPostIds.length, 1);

    controller.send("toggleMultiSelect");
    await settled();

    assert.false(
      controller.multiSelect,
      "calling 'toggleMultiSelect' twice disables multi selection mode"
    );
    assert.strictEqual(
      controller.selectedPostIds.length,
      0,
      "toggling 'multiSelect' clears 'selectedPostIds'"
    );
  });

  test("selectedPosts", function (assert) {
    const model = topicWithStream.call(this, {
      posts: [{ id: 1 }, { id: 2 }, { id: 3 }],
    });
    const controller = getOwner(this).lookup("controller:topic");
    controller.setProperties({ model });

    controller.set("selectedPostIds", [1, 2, 42]);

    assert.strictEqual(
      controller.selectedPosts.length,
      2,
      "selectedPosts only contains already loaded posts"
    );
    assert.false(
      controller.selectedPosts.some((p) => p === undefined),
      "selectedPosts only contains valid post objects"
    );
  });

  test("selectedAllPosts", function (assert) {
    const model = topicWithStream.call(this, { stream: [1, 2, 3] });
    const controller = getOwner(this).lookup("controller:topic");
    controller.setProperties({ model });

    controller.set("selectedPostIds", [1, 2]);
    assert.false(controller.selectedAllPosts, "not all posts are selected");

    controller.selectedPostIds.push(3);
    assert.true(controller.selectedAllPosts, "all posts are selected");

    controller.selectedPostIds.push(42);
    assert.true(
      controller.selectedAllPosts,
      "all posts (including filtered posts) are selected"
    );

    model.setProperties({
      "postStream.isMegaTopic": true,
      posts_count: 1,
    });
    assert.true(
      controller.selectedAllPosts,
      "uses the topic's post count for mega-topics"
    );
  });

  test("selectedPostsUsername", function (assert) {
    const model = topicWithStream.call(this, {
      posts: [
        { id: 1, username: "gary" },
        { id: 2, username: "gary" },
        { id: 3, username: "lili" },
      ],
      stream: [1, 2, 3],
    });
    const controller = getOwner(this).lookup("controller:topic");
    controller.setProperties({ model });

    assert.strictEqual(
      controller.selectedPostsUsername,
      undefined,
      "no username when no selected posts"
    );

    controller.selectedPostIds.push(1);
    assert.strictEqual(
      controller.selectedPostsUsername,
      "gary",
      "username of the selected posts"
    );

    controller.selectedPostIds.push(2);
    assert.strictEqual(
      controller.selectedPostsUsername,
      "gary",
      "username of all the selected posts when same user"
    );

    controller.selectedPostIds.push(3);
    assert.strictEqual(
      controller.selectedPostsUsername,
      undefined,
      "no username when more than 1 user"
    );

    controller.selectedPostIds.splice(2, 1, 42);
    assert.strictEqual(
      controller.selectedPostsUsername,
      undefined,
      "no username when not already loaded posts are selected"
    );
  });

  test("showSelectedPostsAtBottom", function (assert) {
    const model = this.store.createRecord("topic", { posts_count: 3 });
    const controller = getOwner(this).lookup("controller:topic");
    controller.setProperties({ model });

    assert.false(controller.showSelectedPostsAtBottom, "false on desktop");

    forceMobile();

    assert.false(
      controller.showSelectedPostsAtBottom,
      "requires at least 3 posts on mobile"
    );

    model.set("posts_count", 4);
    assert.true(
      controller.showSelectedPostsAtBottom,
      "true when mobile and more than 3 posts"
    );
  });

  test("canDeleteSelected", function (assert) {
    const currentUser = this.store.createRecord("user", { admin: false });
    const model = topicWithStream.call(this, {
      posts: [
        { id: 1, can_delete: false },
        { id: 2, can_delete: true },
        { id: 3, can_delete: true },
      ],
      stream: [1, 2, 3],
    });

    const controller = getOwner(this).lookup("controller:topic");
    controller.setProperties({
      model,
      currentUser,
    });

    assert.false(
      controller.canDeleteSelected,
      "false when no posts are selected"
    );

    controller.selectedPostIds.push(1);
    assert.false(
      controller.canDeleteSelected,
      "false when can't delete one of the selected posts"
    );

    controller.selectedPostIds.splice(0, 1, 2, 3);
    assert.true(
      controller.canDeleteSelected,
      "true when all selected posts can be deleted"
    );

    controller.selectedPostIds.push(1);
    assert.false(
      controller.canDeleteSelected,
      "false when all posts are selected and user is staff"
    );

    currentUser.set("admin", true);
    assert.true(
      controller.canDeleteSelected,
      "true when all posts are selected and user is staff"
    );
  });

  test("Can split/merge topic", function (assert) {
    const model = topicWithStream.call(this, {
      posts: [
        { id: 1, post_number: 1, post_type: 1 },
        { id: 2, post_number: 2, post_type: 4 },
        { id: 3, post_number: 3, post_type: 1 },
      ],
      stream: [1, 2, 3],
    });
    model.set("details.can_move_posts", false);

    const controller = getOwner(this).lookup("controller:topic");
    controller.setProperties({ model });

    assert.false(
      controller.canMergeTopic,
      "can't merge topic when no posts are selected"
    );

    controller.selectedPostIds.push(1);

    assert.false(
      controller.canMergeTopic,
      "can't merge topic when can't move posts"
    );

    model.set("details.can_move_posts", true);

    assert.true(controller.canMergeTopic, "can merge topic");

    removeValueFromArray(controller.selectedPostIds, 1);
    controller.selectedPostIds.push(2);

    assert.true(
      controller.canMergeTopic,
      "can merge topic when 1st post is not a regular post"
    );

    controller.selectedPostIds.push(3);

    assert.true(
      controller.canMergeTopic,
      "can merge topic when all posts are selected"
    );
  });

  test("admin canChangeOwner", function (assert) {
    const currentUser = this.store.createRecord("user", {
      admin: false,
      can_change_post_owner: false,
    });
    const model = topicWithStream.call(this, {
      posts: [
        { id: 1, username: "gary" },
        { id: 2, username: "lili" },
      ],
      stream: [1, 2],
    });
    model.set("currentUser", currentUser);

    const controller = getOwner(this).lookup("controller:topic");
    controller.setProperties({ model, currentUser });

    assert.false(controller.canChangeOwner, "false when no posts are selected");

    controller.selectedPostIds.push(1);
    assert.false(controller.canChangeOwner, "false when not admin");

    currentUser.set("admin", true);
    // For admin, can_change_post_owner will be set on the model
    currentUser.set("can_change_post_owner", true);

    assert.true(
      controller.canChangeOwner,
      "true when admin and one post is selected"
    );

    controller.selectedPostIds.push(2);
    assert.false(
      controller.canChangeOwner,
      "false when admin but more than 1 user"
    );
  });

  test("moderator canChangeOwner", function (assert) {
    const currentUser = this.store.createRecord("user", {
      moderator: false,
      can_change_post_owner: false,
    });
    const model = topicWithStream.call(this, {
      posts: [
        { id: 1, username: "gary" },
        { id: 2, username: "lili" },
      ],
      stream: [1, 2],
    });
    model.set("currentUser", currentUser);

    const siteSettings = getOwner(this).lookup("service:site-settings");
    siteSettings.moderators_change_post_ownership = true;

    const controller = getOwner(this).lookup("controller:topic");
    controller.setProperties({ model, currentUser });

    assert.false(controller.canChangeOwner, "false when no posts are selected");

    controller.selectedPostIds.push(1);
    assert.false(controller.canChangeOwner, "false when not moderator");

    currentUser.set("moderator", true);
    // For a moderator, can_change_post_owner would be set on the model
    currentUser.set("can_change_post_owner", true);

    assert.true(
      controller.canChangeOwner,
      "true when moderator and one post is selected"
    );

    controller.selectedPostIds.push(2);
    assert.false(
      controller.canChangeOwner,
      "false when moderator but more than 1 user"
    );
  });

  test("canChangeOwner", function (assert) {
    const currentUser = this.store.createRecord("user", {
      can_change_post_owner: false,
    });
    const model = topicWithStream.call(this, {
      posts: [
        { id: 1, username: "gary" },
        { id: 2, username: "lili" },
      ],
      stream: [1, 2],
    });
    model.set("currentUser", currentUser);

    const controller = getOwner(this).lookup("controller:topic");
    controller.setProperties({ model, currentUser });

    assert.false(controller.canChangeOwner, "false when no posts are selected");

    controller.selectedPostIds.push(1);
    assert.false(
      controller.canChangeOwner,
      "false when can_change_post_owner is false"
    );

    currentUser.set("can_change_post_owner", true);
    assert.true(
      controller.canChangeOwner,
      "true when can_change_post_owner and one post is selected"
    );

    controller.selectedPostIds.push(2);
    assert.false(
      controller.canChangeOwner,
      "false when can_change_post_owner but more than 1 user"
    );
  });

  test("canMergePosts", function (assert) {
    const model = topicWithStream.call(this, {
      posts: [
        { id: 1, username: "gary", can_delete: true },
        { id: 2, username: "lili", can_delete: true },
        { id: 3, username: "gary", can_delete: false },
        { id: 4, username: "gary", can_delete: true },
      ],
      stream: [1, 2, 3],
    });

    const controller = getOwner(this).lookup("controller:topic");
    controller.setProperties({ model });

    assert.false(controller.canMergePosts, "false when no posts are selected");

    controller.selectedPostIds.push(1);
    assert.false(
      controller.canMergePosts,
      "false when only one post is selected"
    );

    controller.selectedPostIds.push(2);
    assert.false(
      controller.canMergePosts,
      "false when selected posts are from different users"
    );

    controller.selectedPostIds.splice(1, 1, 3);
    assert.false(
      controller.canMergePosts,
      "false when selected posts can't be deleted"
    );

    controller.selectedPostIds.splice(1, 1, 4);
    assert.true(
      controller.canMergePosts,
      "true when all selected posts are deletable and by the same user"
    );
  });

  test("Select/deselect all", function (assert) {
    const controller = getOwner(this).lookup("controller:topic");
    const model = topicWithStream.call(this, { stream: [1, 2, 3] });
    controller.setProperties({ model });

    assert.strictEqual(
      controller.selectedPostsCount,
      0,
      "no posts selected by default"
    );

    controller.send("selectAll");
    assert.strictEqual(
      controller.selectedPostsCount,
      3,
      "calling 'selectAll' selects all posts"
    );

    controller.send("deselectAll");
    assert.strictEqual(
      controller.selectedPostsCount,
      0,
      "calling 'deselectAll' deselects all posts"
    );
  });

  test("togglePostSelection", function (assert) {
    const controller = getOwner(this).lookup("controller:topic");

    assert.strictEqual(
      controller.selectedPostIds[0],
      undefined,
      "no posts selected by default"
    );

    controller.send("togglePostSelection", { id: 1 });
    assert.strictEqual(
      controller.selectedPostIds[0],
      1,
      "adds the selected post id if not already selected"
    );

    controller.send("togglePostSelection", { id: 1 });
    assert.strictEqual(
      controller.selectedPostIds[0],
      undefined,
      "removes the selected post id if already selected"
    );
  });

  test("selectBelow", function (assert) {
    const site = getOwner(this).lookup("service:site");
    site.set("post_types", { small_action: 3, whisper: 4 });

    const model = topicWithStream.call(this, {
      stream: [1, 2, 3, 4, 5, 6, 7, 8],
      posts: [
        { id: 5, cooked: "whisper post", post_type: 4 },
        { id: 6, cooked: "a small action", post_type: 3 },
        { id: 7, cooked: "", post_type: 4 },
      ],
    });

    const controller = getOwner(this).lookup("controller:topic");
    controller.setProperties({ model });

    assert.deepEqual(
      controller.selectedPostIds,
      [],
      "no posts selected by default"
    );

    controller.send("selectBelow", { id: 3 });
    assert.deepEqual(controller.selectedPostIds, [3, 4, 5, 8]);
  });

  test("selectReplies", async function (assert) {
    pretender.get("/posts/1/reply-ids.json", () =>
      response([{ id: 2, level: 1 }])
    );

    const model = topicWithStream.call(this, {
      posts: [{ id: 1 }, { id: 2 }],
    });

    const controller = getOwner(this).lookup("controller:topic");
    controller.setProperties({ model });

    controller.send("selectReplies", { id: 1 });
    await settled();

    assert.strictEqual(
      controller.selectedPostsCount,
      2,
      "selects two, the post and its replies"
    );

    controller.send("togglePostSelection", { id: 1 });
    assert.strictEqual(
      controller.selectedPostsCount,
      1,
      "is selecting one only"
    );
    assert.strictEqual(
      controller.selectedPostIds[0],
      2,
      "is selecting the reply id"
    );

    controller.send("selectReplies", { id: 1 });
    await settled();

    assert.strictEqual(
      controller.selectedPostsCount,
      2,
      "is selecting two, even if reply was already selected"
    );
  });

  test("topVisibleChanged", function (assert) {
    const model = topicWithStream.call(this, {
      posts: [{ id: 1 }],
    });
    const controller = getOwner(this).lookup("controller:topic");
    controller.setProperties({ model });
    const placeholder = new Placeholder("post-placeholder");

    assert.strictEqual(
      controller.send("topVisibleChanged", {
        post: placeholder,
      }),
      undefined,
      "works with a post-placeholder"
    );
  });

  test("deletePost - no modal is shown if post does not have replies", async function (assert) {
    pretender.get("/posts/2/reply-ids.json", () => response([]));

    let destroyed;
    const post = EmberObject.create({
      id: 2,
      post_number: 2,
      can_delete: true,
      reply_count: 3,
      destroy: async () => (destroyed = true),
    });

    const currentUser = EmberObject.create({ moderator: true });
    const model = topicWithStream.call(this, {
      stream: [2, 3, 4],
      posts: [post, { id: 3 }, { id: 4 }],
    });

    const controller = getOwner(this).lookup("controller:topic");
    controller.setProperties({ model, currentUser });

    controller.send("deletePost", post);
    await settled();

    assert.true(destroyed, "post was destroyed");
  });

  test("topic-controller:finished-editing behavior transformer", async function (assert) {
    const controller = getOwner(this).lookup("controller:topic");
    const model = this.store.createRecord("topic", {
      id: 123,
      title: "Test",
    });
    controller.setProperties({ model });
    controller.set("editingTopic", true);

    sinon.stub(model.constructor, "update").resolves();
    sinon.stub(controller, "send");

    withPluginApi((api) => {
      api.registerBehaviorTransformer(
        "topic-controller:finished-editing",
        ({ next }) => {
          if (controller.blockWithTransformer) {
            return;
          }
          next();
        }
      );
    });

    controller.blockWithTransformer = true;
    await controller.finishedEditingTopic();

    assert.true(
      controller.editingTopic,
      "transformer blocked finishedEditingTopic"
    );

    controller.blockWithTransformer = false;
    await controller.finishedEditingTopic();
    assert.false(
      controller.editingTopic,
      "transformer allowed finishedEditingTopic"
    );
  });

  test("onMessage skips new posts from ignored users", async function (assert) {
    const topic = topicWithStream.call(this, {
      posts: [{ id: 1, post_number: 1 }],
      stream: [1],
    });
    const controller = getOwner(this).lookup("controller:topic");
    controller.setProperties({ model: topic });

    const user = this.store.createRecord("user", {
      username: "eviltrout",
      id: 321,
      ignored_users: ["ignored-user"],
    });
    getOwner(this).unregister("service:current-user");
    getOwner(this).register("service:current-user", user, {
      instantiate: false,
    });

    const stub = sinon
      .stub(topic.postStream, "triggerNewPostsInStream")
      .resolves();

    controller.onMessage({
      type: "created",
      id: 101,
      username: "ignored-user",
      user_id: 321,
    });
    await settled();

    assert.false(
      topic.postStream.stream.includes(101),
      "ignored user's post is not added to the stream"
    );
    assert.false(
      stub.called,
      "ignored user's post is not fetched into the stream"
    );
  });

  test("retryOnRateLimit retries a 429 that only carries a Retry-After header", async function (assert) {
    const controller = getOwner(this).lookup("controller:topic");
    controller.setProperties({ model: this.store.createRecord("topic") });

    const rateLimited = {
      jqXHR: {
        status: TOO_MANY_REQUESTS,
        getResponseHeader: (name) => (name === "Retry-After" ? "1" : null),
      },
    };

    const promise = sinon.stub();
    promise.onFirstCall().callsFake(() => Promise.reject(rateLimited));
    promise.onSecondCall().resolves();

    controller.retryOnRateLimit(2, promise);
    await settled();

    assert.strictEqual(promise.callCount, 2, "the request is retried");
  });

  test("retryOnRateLimit does not swallow errors that are not rate limits", async function (assert) {
    const controller = getOwner(this).lookup("controller:topic");
    controller.setProperties({ model: this.store.createRecord("topic") });

    const promise = sinon
      .stub()
      .callsFake(() => Promise.reject({ jqXHR: { status: 500 } }));

    await assert.rejects(
      controller.retryOnRateLimit(2, promise),
      "the error reaches the caller"
    );
    assert.strictEqual(promise.callCount, 1, "it is not retried");
  });

  test("onMessage live-inserts new posts from regular users", async function (assert) {
    const topic = topicWithStream.call(this, {
      posts: [{ id: 1, post_number: 1 }],
      stream: [1],
    });
    const controller = getOwner(this).lookup("controller:topic");
    controller.setProperties({ model: topic });

    const user = this.store.createRecord("user", {
      username: "eviltrout",
      id: 321,
    });
    getOwner(this).unregister("service:current-user");
    getOwner(this).register("service:current-user", user, {
      instantiate: false,
    });

    const stub = sinon
      .stub(topic.postStream, "triggerNewPostsInStream")
      .resolves();

    controller.onMessage({
      type: "created",
      id: 101,
      username: "regular-user",
      user_id: 321,
    });
    await settled();

    assert.true(
      stub.calledOnce,
      "regular user's post is fetched into the stream"
    );
  });

  test("pinning keeps the server's shape for pinned_at", async function (assert) {
    const controller = getOwner(this).lookup("controller:topic");
    const model = this.store.createRecord("topic", { id: 1 });
    sinon.stub(model, "saveStatus").resolves();
    controller.setProperties({ model });

    await controller.togglePinned();
    assert.strictEqual(
      typeof model.pinned_at,
      "string",
      "pinning in the category stores a string, like the server sends"
    );
    assert.strictEqual(
      new Date(model.pinned_at).toISOString(),
      model.pinned_at,
      "pinning in the category stores an ISO 8601 timestamp"
    );

    await controller.togglePinned();
    assert.strictEqual(model.pinned_at, null, "unpinning clears it");

    await controller.pinGlobally();
    assert.strictEqual(
      typeof model.pinned_at,
      "string",
      "pinning globally stores a string, like the server sends"
    );
    assert.strictEqual(
      new Date(model.pinned_at).toISOString(),
      model.pinned_at,
      "pinning globally stores an ISO 8601 timestamp"
    );
  });
});
