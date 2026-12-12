import { settled, waitUntil } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import { NESTED_VIEW_CACHE_FORMAT_VERSION } from "discourse/lib/nested-view-cache-snapshot";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { logIn } from "discourse/tests/helpers/qunit-helpers";

module("Unit | Controller | nested", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.currentUser = logIn(this.owner);
    this.appEvents = this.owner.lookup("service:app-events");
    this.controller = this.owner.lookup("controller:nested");
    this.nestedViewCache = this.owner.lookup("service:nested-view-cache");
    this.store = this.owner.lookup("service:store");
  });

  hooks.afterEach(function () {
    this.controller.unsubscribe();
    this.controller.topic = null;
    this.controller.context = null;
    this.controller.contextMode = false;
    this.controller.rootNodes = [];
    this.controller.newRootPostIds = [];
  });

  function buildTopic(store, id) {
    return store.createRecord("topic", {
      id,
      slug: `topic-${id}`,
    });
  }

  function buildPost(store, topic, id, postNumber) {
    const post = store.createRecord("post", {
      id,
      post_number: postNumber,
      topic,
    });
    post.topic = topic;
    return post;
  }

  test("post registry events are scoped to the current topic", function (assert) {
    const previousTopic = buildTopic(this.store, 509);
    const currentTopic = buildTopic(this.store, 724);
    const previousPost = buildPost(this.store, previousTopic, 1001, 2);
    const currentPost = buildPost(this.store, currentTopic, 2001, 2);

    this.controller.topic = currentTopic;
    this.controller.subscribe();

    this.appEvents.trigger("nested-replies:post-registered", previousPost);

    assert.false(
      this.controller.postRegistry.has(2),
      "ignores post registration from a previous topic"
    );

    this.appEvents.trigger("nested-replies:post-registered", currentPost);
    this.appEvents.trigger("nested-replies:post-unregistered", previousPost);

    assert.strictEqual(
      this.controller.postRegistry.get(2),
      currentPost,
      "does not unregister the current topic post for a stale same-number post"
    );

    this.appEvents.trigger("nested-replies:post-unregistered", currentPost);

    assert.false(
      this.controller.postRegistry.has(2),
      "unregisters the matching current topic post"
    );
  });

  test("own root message inserts a processed root node", async function (assert) {
    const topic = buildTopic(this.store, 724);
    const postId = 2001;

    this.controller.topic = topic;
    this.controller.rootNodes = [];
    this.controller.newRootPostIds = [];

    pretender.get(`/posts/${postId}.json`, () =>
      response({
        id: postId,
        post_number: 2,
        topic_id: topic.id,
        user_id: this.currentUser.id,
        username: this.currentUser.username,
        avatar_template: this.currentUser.avatar_template,
        cooked: "<p>Own root reply</p>",
        created_at: "2026-01-01T00:00:00.000Z",
        actions_summary: [],
        direct_reply_count: 0,
        total_descendant_count: 0,
        reply_to_post_number: null,
        children: [],
      })
    );

    this.controller._onMessage(
      { type: "created", id: postId, user_id: this.currentUser.id },
      null,
      123
    );
    await settled();

    assert.strictEqual(
      this.controller.rootNodes.length,
      1,
      "inserts the own root reply immediately"
    );
    assert.strictEqual(
      this.controller.rootNodes[0].post.id,
      postId,
      "stores the fetched post"
    );
    assert.strictEqual(
      this.controller.rootNodes[0]._renderKey,
      postId,
      "preserves the processed node render key"
    );
    assert.deepEqual(
      this.controller.newRootPostIds,
      [],
      "does not queue own root replies behind the new replies banner"
    );
  });

  test("context view ignores live root replies", async function (assert) {
    const topic = buildTopic(this.store, 724);
    const contextRoot = buildPost(this.store, topic, 1001, 2);
    const ownPostId = 2001;
    const otherPostId = 2002;

    this.controller.topic = topic;
    this.controller.contextMode = true;
    this.controller.rootNodes = [{ post: contextRoot, children: [] }];
    this.controller.newRootPostIds = [];

    pretender.get(`/posts/${ownPostId}.json`, () =>
      response({
        id: ownPostId,
        post_number: 3,
        topic_id: topic.id,
        user_id: this.currentUser.id,
        username: this.currentUser.username,
        avatar_template: this.currentUser.avatar_template,
        cooked: "<p>Own root reply</p>",
        created_at: "2026-01-01T00:00:00.000Z",
        actions_summary: [],
        direct_reply_count: 0,
        total_descendant_count: 0,
        reply_to_post_number: null,
        children: [],
      })
    );
    pretender.get(`/posts/${otherPostId}.json`, () =>
      response({
        id: otherPostId,
        post_number: 4,
        topic_id: topic.id,
        user_id: 999,
        username: "other-user",
        avatar_template: "/letter_avatar_proxy/v4/letter/o/25/48.png",
        cooked: "<p>Other root reply</p>",
        created_at: "2026-01-01T00:00:00.000Z",
        actions_summary: [],
        direct_reply_count: 0,
        total_descendant_count: 0,
        reply_to_post_number: null,
        children: [],
      })
    );

    this.controller._onMessage(
      { type: "created", id: ownPostId, user_id: this.currentUser.id },
      null,
      123
    );
    this.controller._onMessage(
      { type: "created", id: otherPostId, user_id: 999 },
      null,
      124
    );
    await settled();

    assert.deepEqual(
      this.controller.rootNodes.map((node) => node.post.id),
      [contextRoot.id],
      "keeps the context branch isolated from new root replies"
    );
    assert.deepEqual(
      this.controller.newRootPostIds,
      [],
      "does not show the new root replies banner in context mode"
    );
    assert.strictEqual(
      this.controller.newRootPostCount,
      0,
      "reports no visible new root replies in context mode"
    );
  });

  for (const eventType of ["deleted", "recovered"]) {
    test(`refreshes the nested tree after an immediate withdrawal ${eventType} event`, async function (assert) {
      const topic = buildTopic(this.store, 724);
      const post = buildPost(this.store, topic, 2001, 2);

      this.controller.topic = topic;
      this.controller.postRegistry.set(post.post_number, post);

      pretender.get(`/posts/${post.id}.json`, () => response(404, {}));

      const router = this.owner.lookup("service:router");
      const refresh = sinon.stub(router, "refresh").resolves();

      try {
        this.controller._onMessage(
          {
            type: eventType,
            id: post.id,
            user_id: this.currentUser.id,
            immediately_withdrawn: true,
          },
          null,
          123
        );

        await settled();

        assert.true(
          refresh.calledOnce,
          "refreshes viewer-specific nested relationships"
        );
      } finally {
        refresh.restore();
      }
    });
  }

  test("deleting a regular post does not expose the activity log", function (assert) {
    const topic = buildTopic(this.store, 724);
    const post = buildPost(this.store, topic, 2001, 2);

    this.controller.topic = topic;
    this.controller.postRegistry.set(post.post_number, post);

    this.controller._onMessage(
      { type: "deleted", id: post.id, user_id: this.currentUser.id },
      null,
      123
    );

    assert.false(
      Boolean(this.controller.topic.has_activity_log),
      "keeps the activity link hidden"
    );
  });

  test("a late immediate withdrawal response preserves refreshed author content", async function (assert) {
    const topic = buildTopic(this.store, 724);
    const post = buildPost(this.store, topic, 2001, 2);

    post.setProperties({
      can_delete: true,
      cooked: "<p>Original content</p>",
    });

    this.controller.topic = topic;
    this.controller.postRegistry.set(post.post_number, post);

    let resolveDelete;

    const deletion = new Promise((resolve) => {
      resolveDelete = resolve;
    });

    const destroy = sinon.stub(post, "destroy").returns(deletion);

    const dialog = this.owner.lookup("service:dialog");
    const confirm = sinon
      .stub(dialog, "yesNoConfirm")
      .callsFake(({ didConfirm }) => {
        didConfirm();
      });

    const router = this.owner.lookup("service:router");

    const refresh = sinon.stub(router, "refresh").callsFake(async () => {
      post.setProperties({
        deleted_at: new Date(),
        deleted_post_placeholder: false,
        can_recover: true,
        cooked: "<p>Original content</p>",
      });
    });

    try {
      this.controller.deletePost(post);

      this.controller._onMessage(
        {
          type: "deleted",
          id: post.id,
          user_id: this.currentUser.id,
          immediately_withdrawn: true,
        },
        null,
        123
      );

      await settled();

      assert.true(refresh.calledOnce);

      resolveDelete({ immediately_withdrawn: true });

      await settled();

      assert.strictEqual(
        post.cooked,
        "<p>Original content</p>",
        "late DELETE response does not erase refreshed author content"
      );

      assert.false(post.deleted_post_placeholder);
      assert.true(post.can_recover);
    } finally {
      destroy.restore();
      confirm.restore();
      refresh.restore();
    }
  });

  test("context view ignores queued new root replies", async function (assert) {
    const topic = buildTopic(this.store, 724);
    const contextRoot = buildPost(this.store, topic, 1001, 2);

    this.controller.topic = topic;
    this.controller.contextMode = true;
    this.controller.rootNodes = [{ post: contextRoot, children: [] }];
    this.controller.newRootPostIds = [2001];

    assert.strictEqual(
      this.controller.newRootPostCount,
      0,
      "hides queued root replies while rendering context"
    );

    await this.controller.loadNewRoots();

    assert.deepEqual(
      this.controller.newRootPostIds,
      [],
      "clears stale queued roots without loading them"
    );
    assert.deepEqual(
      this.controller.rootNodes.map((node) => node.post.id),
      [contextRoot.id],
      "keeps the context branch unchanged"
    );
  });

  for (const eventType of ["deleted", "recovered"]) {
    test(`ignores stale root pagination after an immediate withdrawal ${eventType} event`, async function (assert) {
      const topic = buildTopic(this.store, 724);
      const survivingPost = buildPost(this.store, topic, 2001, 2);
      const stalePostId = 2002;

      const refreshedRoots = [{ post: survivingPost, children: [] }];

      this.controller.setProperties({
        topic,
        rootNodes: refreshedRoots,
        page: 0,
        hasMoreRoots: true,
        sort: "top",
        effectiveSort: "top",
      });

      pretender.get(`/n/${topic.slug}/${topic.id}.json`, () =>
        response({
          roots: [
            {
              id: stalePostId,
              post_number: 3,
              topic_id: topic.id,
              user_id: 999,
              username: "other-user",
              avatar_template: "/letter_avatar_proxy/v4/letter/o/25/48.png",
              cooked: "<p>Stale reply content</p>",
              created_at: "2026-01-01T00:00:00.000Z",
              actions_summary: [],
              direct_reply_count: 0,
              total_descendant_count: 0,
              reply_to_post_number: null,
              children: [],
            },
          ],
          page: 1,
          has_more_roots: false,
        })
      );

      const router = this.owner.lookup("service:router");
      const refresh = sinon.stub(router, "refresh").callsFake(async () => {
        this.controller.setProperties({
          rootNodes: refreshedRoots,
          page: 0,
          hasMoreRoots: true,
          loadingMore: false,
        });
      });

      try {
        const pendingPage = this.controller.loadMoreRoots();

        assert.true(this.controller.loadingMore);

        this.controller._onMessage(
          {
            type: eventType,
            id: stalePostId,
            user_id: 999,
            immediately_withdrawn: true,
          },
          null,
          123
        );

        assert.true(refresh.calledOnce);

        await pendingPage;
        await settled();

        assert.deepEqual(
          this.controller.rootNodes.map((node) => node.post.id),
          [survivingPost.id],
          "does not append roots from the previous view"
        );

        assert.strictEqual(
          this.controller.page,
          0,
          "preserves the refreshed page number"
        );

        assert.true(
          this.controller.hasMoreRoots,
          "preserves refreshed pagination availability"
        );
      } finally {
        refresh.restore();
      }
    });
  }

  test("stale root pagination cannot clear a newer request's loading state", async function (assert) {
    const topic = buildTopic(this.store, 724);
    const requests = [];

    this.controller.setProperties({
      topic,
      rootNodes: [],
      page: 0,
      hasMoreRoots: true,
      sort: "top",
      effectiveSort: "top",
    });

    pretender.get(
      `/n/${topic.slug}/${topic.id}.json`,
      (request) => {
        requests.push(request);

        return response({
          roots: [],
          page: requests.length === 1 ? 77 : 1,
          has_more_roots: false,
        });
      },
      true
    );

    const router = this.owner.lookup("service:router");
    const refresh = sinon.stub(router, "refresh").resolves();

    try {
      const oldPage = this.controller.loadMoreRoots();

      await waitUntil(() => requests.length === 1);

      this.controller._onMessage(
        {
          type: "deleted",
          id: 2001,
          user_id: 999,
          immediately_withdrawn: true,
        },
        null,
        123
      );

      assert.false(
        this.controller.loadingMore,
        "invalidates the obsolete pagination request"
      );

      const newPage = this.controller.loadMoreRoots();

      await waitUntil(() => requests.length === 2);

      assert.true(this.controller.loadingMore);

      pretender.resolve(requests[0]);
      await oldPage;

      assert.true(
        this.controller.loadingMore,
        "obsolete request cannot clear the newer loading state"
      );

      assert.strictEqual(this.controller.page, 0);
      assert.true(this.controller.hasMoreRoots);

      pretender.resolve(requests[1]);
      await newPage;
      await settled();

      assert.false(this.controller.loadingMore);
      assert.strictEqual(this.controller.page, 1);
      assert.false(this.controller.hasMoreRoots);
    } finally {
      refresh.restore();
    }
  });

  for (const eventType of ["deleted", "recovered"]) {
    for (const requestType of [
      "queued root",
      "own root creation",
      "other root creation",
      "child creation",
    ]) {
      test(`ignores stale ${requestType} after an immediate withdrawal ${eventType} event`, async function (assert) {
        const topic = buildTopic(this.store, 724);
        const survivingPost = buildPost(this.store, topic, 2001, 2);
        const stalePostId = 2002;
        const refreshedRoots = [{ post: survivingPost, children: [] }];

        const userId =
          requestType === "own root creation" ? this.currentUser.id : 999;

        this.controller.setProperties({
          topic,
          rootNodes: refreshedRoots,
          newRootPostIds: requestType === "queued root" ? [stalePostId] : [],
        });

        let pendingRequest;

        pretender.get(
          `/posts/${stalePostId}.json`,
          (request) => {
            pendingRequest = request;

            return response({
              id: stalePostId,
              post_number: 3,
              topic_id: topic.id,
              user_id: userId,
              username: "reply-author",
              avatar_template: "/letter_avatar_proxy/v4/letter/r/25/48.png",
              cooked: "<p>Stale reply content</p>",
              created_at: "2026-01-01T00:00:00.000Z",
              actions_summary: [],
              direct_reply_count: 0,
              total_descendant_count: 0,
              reply_to_post_number:
                requestType === "child creation"
                  ? survivingPost.post_number
                  : null,
              children: [],
            });
          },
          true
        );

        const childCreated = sinon.spy();

        this.appEvents.on("nested-replies:child-created", this, childCreated);

        const router = this.owner.lookup("service:router");

        const refresh = sinon.stub(router, "refresh").callsFake(async () => {
          this.controller.setProperties({
            rootNodes: refreshedRoots,
            newRootPostIds: [],
          });
        });

        try {
          let pendingLoad;

          if (requestType === "queued root") {
            pendingLoad = this.controller.loadNewRoots();
          } else {
            this.controller._onMessage(
              {
                type: "created",
                id: stalePostId,
                user_id: userId,
              },
              null,
              123
            );
          }

          await waitUntil(() => pendingRequest);

          this.controller._onMessage(
            {
              type: eventType,
              id: stalePostId,
              user_id: userId,
              immediately_withdrawn: true,
            },
            null,
            124
          );

          assert.true(refresh.calledOnce);

          pretender.resolve(pendingRequest);

          await pendingLoad;
          await settled();

          assert.deepEqual(
            this.controller.rootNodes.map((node) => node.post.id),
            [survivingPost.id],
            "does not insert stale roots"
          );

          assert.deepEqual(
            this.controller.newRootPostIds,
            [],
            "does not queue stale roots"
          );

          assert.false(
            childCreated.called,
            "does not dispatch stale child replies"
          );
        } finally {
          refresh.restore();

          this.appEvents.off(
            "nested-replies:child-created",
            this,
            childCreated
          );
        }
      });
    }
  }

  test("root pagination uses the effective sort", async function (assert) {
    const topic = buildTopic(this.store, 724);
    let requestedSort;

    pretender.get(`/n/${topic.slug}/${topic.id}.json`, (request) => {
      requestedSort = request.queryParams.sort;
      return response({ roots: [], page: 1, has_more_roots: false });
    });

    this.controller.setProperties({
      topic,
      page: 0,
      hasMoreRoots: true,
      sort: "hot",
      effectiveSort: "top",
    });

    await this.controller.loadMoreRoots();

    assert.strictEqual(
      requestedSort,
      "top",
      "continues the ordering selected by the initial response"
    );
    assert.strictEqual(
      this.controller.sort,
      "hot",
      "keeps the requested sort selected"
    );
  });

  test("deletePost delegates first post deletion to the topic controller", function (assert) {
    const topic = buildTopic(this.store, 724);
    const op = buildPost(this.store, topic, 1001, 1);
    const topicController = this.owner.lookup("controller:topic");
    const opts = { force_destroy: true };
    let destroyArgs;

    topic.destroy = (deletedBy, passedOpts) => {
      destroyArgs = { deletedBy, passedOpts };
    };
    topicController.set("model", topic);

    this.controller.deletePost(op, opts);

    assert.deepEqual(
      destroyArgs,
      { deletedBy: this.currentUser, passedOpts: opts },
      "uses the topic delete path for the OP"
    );
  });

  test("context view still dispatches live child replies", async function (assert) {
    const topic = buildTopic(this.store, 724);
    const childPostId = 2001;
    let childCreatedEvent;
    const captureChildCreated = (event) => {
      childCreatedEvent = event;
    };

    this.controller.topic = topic;
    this.controller.contextMode = true;
    this.appEvents.on(
      "nested-replies:child-created",
      this,
      captureChildCreated
    );

    pretender.get(`/posts/${childPostId}.json`, () =>
      response({
        id: childPostId,
        post_number: 3,
        topic_id: topic.id,
        user_id: this.currentUser.id,
        username: this.currentUser.username,
        avatar_template: this.currentUser.avatar_template,
        cooked: "<p>Child reply</p>",
        created_at: "2026-01-01T00:00:00.000Z",
        actions_summary: [],
        direct_reply_count: 0,
        total_descendant_count: 0,
        reply_to_post_number: 2,
        children: [],
      })
    );

    try {
      this.controller._onMessage(
        { type: "created", id: childPostId, user_id: this.currentUser.id },
        null,
        123
      );
      await settled();

      assert.strictEqual(
        childCreatedEvent?.topicId,
        topic.id,
        "dispatches the update for the current topic"
      );
      assert.strictEqual(
        childCreatedEvent?.parentPostNumber,
        2,
        "targets the parent post"
      );
      assert.strictEqual(
        childCreatedEvent?.post.id,
        childPostId,
        "passes the fetched child post"
      );
      assert.true(childCreatedEvent?.isOwnPost, "marks own replies");
    } finally {
      this.appEvents.off(
        "nested-replies:child-created",
        this,
        captureChildCreated
      );
    }
  });

  test("live deep replies target the capped-depth container", async function (assert) {
    const topic = buildTopic(this.store, 724);
    const root = buildPost(this.store, topic, 1001, 45);
    const secondLevel = buildPost(this.store, topic, 1002, 46);
    const boundaryParent = buildPost(this.store, topic, 1003, 47);
    const boundaryChild = buildPost(this.store, topic, 1004, 48);
    const deepPostId = 2001;
    let childCreatedEvent;

    secondLevel.set("reply_to_post_number", root.post_number);
    boundaryParent.set("reply_to_post_number", secondLevel.post_number);
    boundaryChild.set("reply_to_post_number", boundaryParent.post_number);

    this.owner.lookup(
      "service:site-settings"
    ).nested_replies_cap_nesting_depth = true;
    this.owner.lookup("service:site-settings").nested_replies_max_depth = 3;
    this.controller.topic = topic;
    this.controller.subscribe();
    [root, secondLevel, boundaryParent, boundaryChild].forEach((post) =>
      this.appEvents.trigger("nested-replies:post-registered", post)
    );
    this.appEvents.on("nested-replies:child-created", this, (event) => {
      childCreatedEvent = event;
    });

    pretender.get(`/posts/${deepPostId}.json`, () =>
      response({
        id: deepPostId,
        post_number: 56,
        topic_id: topic.id,
        user_id: this.currentUser.id,
        username: this.currentUser.username,
        avatar_template: this.currentUser.avatar_template,
        cooked: "<p>Deep reply</p>",
        created_at: "2026-01-01T00:00:00.000Z",
        actions_summary: [],
        direct_reply_count: 0,
        total_descendant_count: 0,
        reply_to_post_number: boundaryChild.post_number,
        children: [],
      })
    );

    this.controller._onMessage(
      { type: "created", id: deepPostId, user_id: this.currentUser.id },
      null,
      123
    );
    await settled();

    assert.strictEqual(
      childCreatedEvent?.parentPostNumber,
      boundaryParent.post_number,
      "dispatches beneath the parent whose children render at the depth cap"
    );
  });

  for (const eventType of ["deleted", "recovered"]) {
    for (const requestType of ["acted", "revised", "rebaked"]) {
      test(`ignores stale ${requestType} responses after an immediate withdrawal ${eventType} event`, async function (assert) {
        const topic = buildTopic(this.store, 724);
        const post = buildPost(this.store, topic, 2001, 2);
        const withdrawn = eventType === "deleted";
        const refreshedContent = "<p>Refreshed author content</p>";

        this.controller.topic = topic;
        this.controller.postRegistry.set(post.post_number, post);

        let pendingRequest;

        pretender.get(
          `/posts/${post.id}.json`,
          (request) => {
            pendingRequest = request;

            return response({
              id: post.id,
              post_number: post.post_number,
              topic_id: topic.id,
              cooked: "<p>Stale post content</p>",
              deleted_at: withdrawn ? null : "2026-01-01T00:00:00.000Z",
              can_recover: !withdrawn,
              actions_summary: [],
            });
          },
          true
        );

        const router = this.owner.lookup("service:router");
        const refresh = sinon.stub(router, "refresh").callsFake(async () => {
          post.setProperties({
            cooked: refreshedContent,
            deleted_at: withdrawn ? new Date() : null,
            deleted_post_placeholder: withdrawn,
            can_recover: withdrawn,
          });

          this.controller.postRegistry.set(post.post_number, post);
        });

        try {
          this.controller._onMessage(
            {
              type: requestType,
              id: post.id,
              updated_at: "2026-01-02T00:00:00.000Z",
            },
            null,
            123
          );

          await waitUntil(() => pendingRequest);

          this.controller._onMessage(
            {
              type: eventType,
              id: post.id,
              immediately_withdrawn: true,
            },
            null,
            124
          );

          assert.true(refresh.calledOnce);

          pretender.resolve(pendingRequest);
          await settled();

          assert.strictEqual(
            post.cooked,
            refreshedContent,
            "preserves the authoritative refreshed content"
          );

          assert.strictEqual(
            Boolean(post.deleted_at),
            withdrawn,
            "preserves the refreshed deletion state"
          );

          assert.strictEqual(
            post.deleted_post_placeholder,
            withdrawn,
            "preserves the refreshed placeholder state"
          );

          assert.strictEqual(
            post.can_recover,
            withdrawn,
            "preserves the refreshed recovery permission"
          );
        } finally {
          refresh.restore();
        }
      });
    }
  }

  test("acted event refreshes actionByName so the flag modal stays in sync", async function (assert) {
    const topic = buildTopic(this.store, 724);
    const postId = 3001;

    const post = this.store.createRecord("post", {
      id: postId,
      post_number: 2,
      topic,
      actions_summary: [
        { id: 3, can_act: true }, // off_topic
        { id: 4, can_act: true }, // inappropriate
        { id: 6, can_act: true }, // notify_user
        { id: 7, can_act: true }, // notify_moderators
        { id: 8, can_act: true }, // spam
      ],
    });
    post.topic = topic;

    this.controller.topic = topic;
    this.controller.subscribe();
    this.controller.postRegistry.set(post.post_number, post);

    pretender.get(`/posts/${postId}.json`, () =>
      response({
        id: postId,
        post_number: 2,
        topic_id: topic.id,
        actions_summary: [{ id: 6, acted: true, count: 1 }],
      })
    );

    this.controller._onMessage(
      { type: "acted", id: postId, updated_at: "2026-01-02T00:00:00.000Z" },
      null,
      200
    );
    await settled();

    assert.strictEqual(
      typeof post.actions_summary[0].act,
      "function",
      "rebuilds actions_summary as ActionSummary instances so postActionFor().act() works"
    );

    assert.strictEqual(
      post.actionByName.spam,
      undefined,
      "refreshes actionByName so flagsAvailable no longer offers types the server dropped"
    );
    assert.strictEqual(
      post.actionByName.off_topic,
      undefined,
      "clears every trimmed flag type, not just notify_user"
    );
    assert.true(
      post.actionByName.notify_user.acted,
      "reflects the newly-recorded flag on actionByName"
    );
  });

  test("scroll position persistence avoids full cache snapshots", function (assert) {
    const topic = buildTopic(this.store, 725);
    const anchor = { postNumber: 2, offsetFromTop: 80, scrollY: 1600 };
    const cacheKey = this.nestedViewCache.buildKey(topic.id, { sort: "top" });

    this.controller.topic = topic;
    this.controller.sort = "top";
    sessionStorage.removeItem(`nested-view-scroll:${cacheKey}`);

    this.controller.saveScrollPosition(anchor);

    assert.strictEqual(
      this.nestedViewCache.get(cacheKey),
      null,
      "does not snapshot the full nested model for scroll-only updates"
    );
    assert.deepEqual(
      JSON.parse(sessionStorage.getItem(`nested-view-scroll:${cacheKey}`)),
      anchor,
      "keeps the scroll anchor available for restoration"
    );
  });

  test("focused post cache entries include the mobile focused path", function (assert) {
    const topic = buildTopic(this.store, 724);
    const focusedPost = buildPost(this.store, topic, 2001, 2);
    const focusedPath = [{ post: focusedPost, children: [] }];

    this.controller.topic = topic;
    this.controller.sort = "top";
    this.controller.context = 0;
    this.controller.rootNodes = focusedPath;

    this.controller.setFocusedPostNumber(2, focusedPath);
    this.controller.saveToCache({ postNumber: 2, offsetFromTop: 80 });

    const cached = this.nestedViewCache.get(
      this.nestedViewCache.buildKey(topic.id, {
        sort: "top",
        post_number: 2,
        context: 0,
      })
    );

    assert.strictEqual(
      cached.formatVersion,
      NESTED_VIEW_CACHE_FORMAT_VERSION,
      "stores the current cache snapshot format"
    );
    assert.deepEqual(
      cached.modelData.initialFocusedPath.map((node) => node.post.post_number),
      [2],
      "keeps enough focused-path data to restore the mobile drill-down URL"
    );
    assert.notStrictEqual(
      cached.modelData.initialFocusedPath[0].post,
      focusedPost,
      "stores a post snapshot instead of the live post record"
    );
    assert.notStrictEqual(
      cached.modelData.topic,
      topic,
      "stores a topic snapshot instead of the live topic record"
    );
    assert.strictEqual(
      cached.modelData.postNumber,
      2,
      "stores the post URL cache entry under the focused post number"
    );
    assert.strictEqual(cached.modelData.context, 0, "preserves context depth");
  });

  test("cache snapshots preserve the effective sort", function (assert) {
    const topic = buildTopic(this.store, 726);
    const cacheKey = this.nestedViewCache.buildKey(topic.id, { sort: "hot" });

    this.controller.setProperties({
      topic,
      sort: "hot",
      effectiveSort: "top",
    });
    this.controller.saveToCache();

    assert.strictEqual(
      this.nestedViewCache.get(cacheKey).modelData.effectiveSort,
      "top",
      "restored pagination continues using the original effective sort"
    );
  });
});
