import { settled, waitUntil } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import { USER_OPTION_COMPOSITION_MODES } from "discourse/lib/constants";
import Composer from "discourse/models/composer";
import Draft from "discourse/models/draft";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { logIn } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

module("Unit | Service | composer", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.currentUser = logIn(this.owner);
    this.currentUser.set(
      "user_option.composition_mode",
      USER_OPTION_COMPOSITION_MODES.markdown
    );
    this.composer = this.owner.lookup("service:composer");
    this.composer.showPreview = true;
  });

  function setComposerModel(context) {
    context.composer.set(
      "model",
      context.owner.lookup("service:store").createRecord("composer", {
        action: Composer.CREATE_TOPIC,
        composeState: Composer.OPEN,
      })
    );
  }

  test("importQuote quotes the first post of a mega topic", async function (assert) {
    setComposerModel(this);
    const topic = this.owner
      .lookup("service:store")
      .createRecord("topic", { id: 280 });
    topic.postStream.isMegaTopic = true;
    topic.postStream.stream = [9001];
    this.composer.set("topic", topic);
    pretender.get("/posts/by_number/280/1", () =>
      response({ id: 398, post_number: 1, topic_id: 280 })
    );
    const toolbarEvent = { addText: sinon.spy() };

    await this.composer.importQuote(toolbarEvent);
    await settled();

    assert.true(
      toolbarEvent.addText.calledOnceWith(
        sinon.match("Any plans to support localization")
      )
    );
  });

  test("predicts the markdown preview before a composer model exists", function (assert) {
    assert.true(
      this.composer.allowPreview,
      "markdown allows a preview even before opening"
    );
    assert.true(
      this.composer.isPreviewVisible,
      "the closed composer reserves its final preview width"
    );
  });

  test("predicts no preview for the rich editor before it mounts", function (assert) {
    this.currentUser.set(
      "user_option.composition_mode",
      USER_OPTION_COMPOSITION_MODES.rich
    );
    assert.false(this.composer.allowPreview, "the rich editor has no preview");
    assert.false(
      this.composer.isPreviewVisible,
      "the rich editor does not reserve preview space before it mounts"
    );
  });

  test("mention warnings escape text values", async function (assert) {
    setComposerModel(this);

    const bodies = [];
    this.owner
      .lookup("service:app-events")
      .on("composer-messages:create", (message) => {
        bodies.push(message.body);
      });

    this.composer.cannotSeeMention({
      name: "research & development",
      reason: "category",
    });
    this.composer.cannotSeeMention({
      name: "research & development",
      reason: "not_mentionable",
      isGroup: true,
      notifiedCount: 1,
    });
    this.composer.cannotSeeMention({
      name: "research",
      reason: "category & topic",
    });
    this.composer.groupsMentioned({
      name: "research & development",
      userCount: 1,
      maxMentions: 100,
    });
    await settled();

    assert.true(
      bodies[0].includes("research &amp; development"),
      "escapes the username"
    );
    assert.true(
      bodies[1].includes("research &amp; development"),
      "escapes the group name"
    );
    assert.true(
      bodies[2].includes("category &amp; topic"),
      "escapes an unknown reason in the translation fallback"
    );
    assert.true(
      bodies[3].includes("@research &amp; development"),
      "escapes the mentioned group label"
    );
    assert.true(
      bodies[3].includes("/g/research &amp; development/members"),
      "escapes the mentioned group link"
    );
  });

  test("closing clears the mounted editor override", function (assert) {
    setComposerModel(this);
    this.composer.set("allowPreview", false);

    assert.false(
      this.composer.allowPreview,
      "the mounted editor can override the prediction for this composer"
    );
    this.composer.close();

    assert.true(
      this.composer.allowPreview,
      "the next composer uses the predicted markdown mode"
    );
  });

  test("saveAndCloseComposer closes synchronously and queues final edits behind an in-flight draft save", async function (assert) {
    this.composer.set(
      "model",
      this.owner.lookup("service:store").createRecord("composer", {
        action: Composer.CREATE_TOPIC,
        composeState: Composer.OPEN,
        draftKey: Composer.NEW_TOPIC_KEY,
        draftSequence: 0,
        draftForceSave: true,
        title: "Draft topic title",
        reply: "Draft topic body",
        tags: ["first-tag"],
      })
    );

    const toasts = this.owner.lookup("service:toasts");
    const requests = [];

    pretender.post(
      "/drafts.json",
      (request) => {
        requests.push(request);
        return response({
          draft_sequence: requests.length === 1 ? 7 : 8,
        });
      },
      true
    );

    this.composer.collapse();
    await waitUntil(() => requests.length === 1);

    this.composer.model.set("tags", ["first-tag", "second-tag"]);

    const closed = this.composer.saveAndCloseComposer();

    assert.true(closed, "returns true synchronously");
    assert.strictEqual(
      this.composer.model,
      null,
      "closes the composer synchronously while the save queues"
    );

    pretender.resolve(requests[0]);
    await waitUntil(() => requests.length === 2);
    pretender.resolve(requests[1]);
    await settled();

    const firstParams = new URLSearchParams(requests[0].requestBody);
    const secondParams = new URLSearchParams(requests[1].requestBody);
    const secondData = JSON.parse(secondParams.get("data"));

    assert.strictEqual(requests.length, 2, "sends one final draft save");
    assert.strictEqual(
      firstParams.get("force_save"),
      "true",
      "uses force_save on the preceding save"
    );
    assert.strictEqual(
      secondParams.get("force_save"),
      "false",
      "reads draftForceSave after the preceding save resets it"
    );
    assert.strictEqual(
      secondParams.get("sequence"),
      "7",
      "uses the draft_sequence returned by the in-flight save"
    );
    assert.deepEqual(
      secondData.tags.map((tag) => (typeof tag === "string" ? tag : tag.name)),
      ["first-tag", "second-tag"],
      "persists edits made while the earlier save was in flight"
    );
    assert.strictEqual(
      toasts.activeToasts.length,
      1,
      "shows one draft saved toast"
    );
    assert.strictEqual(
      toasts.activeToasts[0].options.data.theme,
      "success",
      "shows a success toast"
    );
    assert.strictEqual(
      toasts.activeToasts[0].options.data.message,
      i18n("composer.draft_saved"),
      "shows the draft saved message"
    );
  });

  test("saveAndCloseComposer does not let an earlier composer save clear a newer composer's in-flight promise", async function (assert) {
    const toasts = this.owner.lookup("service:toasts");
    const store = this.owner.lookup("service:store");
    const requests = [];

    pretender.post(
      "/drafts.json",
      (request) => {
        requests.push(request);
        return response({ draft_sequence: requests.length * 10 });
      },
      true
    );

    this.composer.set(
      "model",
      store.createRecord("composer", {
        action: Composer.CREATE_TOPIC,
        composeState: Composer.OPEN,
        draftKey: "draft_a",
        draftSequence: 0,
        title: "Draft A",
        reply: "Body A",
      })
    );
    this.composer.saveAndCloseComposer();
    await waitUntil(() => requests.length === 1);

    this.composer.set(
      "model",
      store.createRecord("composer", {
        action: Composer.CREATE_TOPIC,
        composeState: Composer.OPEN,
        draftKey: "draft_b",
        draftSequence: 0,
        title: "Draft B",
        reply: "Body B",
        tags: ["initial"],
      })
    );
    this.composer.collapse();
    await waitUntil(() => requests.length === 2);

    pretender.resolve(requests[0]);
    await waitUntil(() => toasts.activeToasts.length === 1);

    this.composer.model.set("tags", ["initial", "updated"]);
    this.composer.saveAndCloseComposer();

    assert.strictEqual(
      requests.length,
      2,
      "waits for draft B's in-flight save even after draft A finished"
    );

    pretender.resolve(requests[1]);
    await waitUntil(() => requests.length === 3);
    pretender.resolve(requests[2]);
    await settled();

    const finalParams = new URLSearchParams(requests[2].requestBody);
    const finalData = JSON.parse(finalParams.get("data"));

    assert.strictEqual(
      finalParams.get("draft_key"),
      "draft_b",
      "saves draft B's final edits"
    );
    assert.strictEqual(
      finalParams.get("sequence"),
      "20",
      "uses the draft_sequence returned by draft B's autosave"
    );
    assert.deepEqual(
      finalData.tags.map((tag) => (typeof tag === "string" ? tag : tag.name)),
      ["initial", "updated"],
      "preserves draft B's edits made during its autosave"
    );
  });

  test("saveAndCloseComposer skips the queued save when the preceding autosave hits a sequence conflict", async function (assert) {
    this.composer.set(
      "model",
      this.owner.lookup("service:store").createRecord("composer", {
        action: Composer.CREATE_TOPIC,
        composeState: Composer.OPEN,
        draftKey: Composer.NEW_TOPIC_KEY,
        draftSequence: 7,
        title: "Draft title",
        reply: "Draft body",
      })
    );

    const toasts = this.owner.lookup("service:toasts");
    const requests = [];

    pretender.post(
      "/drafts.json",
      (request) => {
        requests.push(request);
        return response(409, { errors: ["conflict"] });
      },
      true
    );

    this.composer.collapse();
    await waitUntil(() => requests.length === 1);

    this.composer.model.set("reply", "Updated draft body");
    this.composer.saveAndCloseComposer();

    pretender.resolve(requests[0]);
    await settled();

    assert.strictEqual(
      requests.length,
      1,
      "does not send a second request that could overwrite another tab's draft"
    );
    assert.strictEqual(
      toasts.activeToasts.length,
      0,
      "does not show a draft saved toast after a sequence conflict"
    );
  });

  test("saveAndCloseComposer surfaces a conflict dialog and omits the success toast when the queued save returns 409", async function (assert) {
    this.composer.set(
      "model",
      this.owner.lookup("service:store").createRecord("composer", {
        action: Composer.CREATE_TOPIC,
        composeState: Composer.OPEN,
        draftKey: Composer.NEW_TOPIC_KEY,
        draftSequence: 0,
        title: "Draft title",
        reply: "Draft body",
      })
    );

    const toasts = this.owner.lookup("service:toasts");
    const dialog = this.owner.lookup("service:dialog");
    const alertSpy = sinon.spy(dialog, "alert");
    const requests = [];

    pretender.post(
      "/drafts.json",
      (request) => {
        requests.push(request);
        if (requests.length === 1) {
          return response({ draft_sequence: 1 });
        }
        return response(409, {
          errors: ["conflict"],
          extras: { description: "Draft edited in another tab" },
        });
      },
      true
    );

    this.composer.collapse();
    await waitUntil(() => requests.length === 1);

    this.composer.model.set("reply", "Updated draft body");
    this.composer.saveAndCloseComposer();

    pretender.resolve(requests[0]);
    await waitUntil(() => requests.length === 2);
    pretender.resolve(requests[1]);
    await settled();

    assert.true(
      alertSpy.calledOnceWith(
        sinon.match({ message: "Draft edited in another tab" })
      ),
      "opens the conflict dialog through Composer#saveDraft"
    );
    assert.strictEqual(
      toasts.activeToasts.length,
      0,
      "does not show a draft saved toast when the queued save conflicts"
    );
  });

  test("saveAndCloseComposer does not overwrite an autosaved draft when an edit is cleared during save", async function (assert) {
    this.composer.set(
      "model",
      this.owner.lookup("service:store").createRecord("composer", {
        action: Composer.EDIT,
        composeState: Composer.OPEN,
        draftKey: "topic_1",
        draftSequence: 0,
        originalText: "Original post text",
        reply: "Edited post text",
      })
    );

    const toasts = this.owner.lookup("service:toasts");
    const requests = [];

    pretender.post(
      "/drafts.json",
      (request) => {
        requests.push(request);
        return response({ draft_sequence: 1 });
      },
      true
    );

    this.composer.collapse();
    await waitUntil(() => requests.length === 1);

    this.composer.model.set("reply", "");
    this.composer.saveAndCloseComposer();

    pretender.resolve(requests[0]);
    await settled();

    assert.strictEqual(
      requests.length,
      1,
      "does not save an empty edit over the in-flight autosave"
    );
    assert.strictEqual(
      toasts.activeToasts.length,
      0,
      "does not show a draft saved toast when nothing was saved"
    );
  });

  test("saveAndCloseComposer still saves final edits when the preceding autosave succeeds with conflict_user", async function (assert) {
    this.composer.set(
      "model",
      this.owner.lookup("service:store").createRecord("composer", {
        action: Composer.EDIT,
        composeState: Composer.OPEN,
        draftKey: "topic_2",
        draftSequence: 5,
        draftForceSave: true,
        originalText: "Original post text",
        reply: "Edit v1",
      })
    );

    const toasts = this.owner.lookup("service:toasts");
    const requests = [];

    pretender.post(
      "/drafts.json",
      (request) => {
        requests.push(request);
        if (requests.length === 1) {
          return response({
            draft_sequence: 8,
            conflict_user: { id: 2, username: "bob" },
          });
        }
        return response({
          draft_sequence: 9,
          conflict_user: { id: 2, username: "bob" },
        });
      },
      true
    );

    this.composer.collapse();
    await waitUntil(() => requests.length === 1);

    this.composer.model.set("reply", "Edit v2");
    this.composer.saveAndCloseComposer();

    pretender.resolve(requests[0]);
    await waitUntil(() => requests.length === 2);
    pretender.resolve(requests[1]);
    await settled();

    const secondParams = new URLSearchParams(requests[1].requestBody);
    const secondData = JSON.parse(secondParams.get("data"));

    assert.strictEqual(requests.length, 2, "sends the final draft save");
    assert.strictEqual(
      secondParams.get("sequence"),
      "8",
      "uses the draft_sequence returned alongside conflict_user"
    );
    assert.strictEqual(
      secondParams.get("force_save"),
      "false",
      "resets draftForceSave after a successful write with conflict_user"
    );
    assert.strictEqual(
      secondData.reply,
      "Edit v2",
      "persists final edits after a 200 conflict_user autosave"
    );
    assert.strictEqual(
      toasts.activeToasts.length,
      1,
      "shows the draft saved toast"
    );
  });

  test("saveAndCloseComposer skips the queued save when disableDrafts is set before the autosave finishes", async function (assert) {
    const model = this.owner.lookup("service:store").createRecord("composer", {
      action: Composer.CREATE_TOPIC,
      composeState: Composer.OPEN,
      draftKey: Composer.NEW_TOPIC_KEY,
      draftSequence: 0,
      title: "Draft title",
      reply: "Draft body",
    });
    this.composer.set("model", model);

    const toasts = this.owner.lookup("service:toasts");
    const requests = [];

    pretender.post(
      "/drafts.json",
      (request) => {
        requests.push(request);
        return response({ draft_sequence: 1 });
      },
      true
    );

    this.composer.collapse();
    await waitUntil(() => requests.length === 1);

    model.set("reply", "Updated draft body");
    this.composer.saveAndCloseComposer();
    model.set("disableDrafts", true);

    pretender.resolve(requests[0]);
    await settled();

    assert.strictEqual(
      requests.length,
      1,
      "does not send the queued save after disableDrafts is set"
    );
    assert.strictEqual(
      toasts.activeToasts.length,
      0,
      "does not show a draft saved toast when the queued save is skipped"
    );
  });

  test("_saveDraft(true) without queueIfSaving retries via debounce with latest edits instead of queueing a snapshot", async function (assert) {
    this.composer.skipAutoSave = true;
    this.composer.set(
      "model",
      this.owner.lookup("service:store").createRecord("composer", {
        action: Composer.CREATE_TOPIC,
        composeState: Composer.OPEN,
        draftKey: Composer.NEW_TOPIC_KEY,
        draftSequence: 0,
        title: "Draft title",
        reply: "Version 1",
      })
    );

    const toasts = this.owner.lookup("service:toasts");
    const requests = [];

    pretender.post(
      "/drafts.json",
      (request) => {
        requests.push(request);
        return response({ draft_sequence: requests.length });
      },
      true
    );

    this.composer.collapse();
    await waitUntil(() => requests.length === 1);

    this.composer._saveDraftDebounce = null;
    this.composer.model.set("reply", "Version 2");
    this.composer._saveDraft(true);
    assert.true(
      Boolean(this.composer._saveDraftDebounce),
      "schedules a debounced retry instead of queueing a snapshot"
    );

    this.composer.model.set("reply", "Version 3");

    pretender.resolve(requests[0]);
    await waitUntil(() => requests.length === 2);
    pretender.resolve(requests[1]);
    await settled();

    const secondParams = new URLSearchParams(requests[1].requestBody);
    const secondData = JSON.parse(secondParams.get("data"));

    assert.strictEqual(
      secondData.reply,
      "Version 3",
      "debounced retry saves the latest edits rather than an earlier snapshot"
    );
    assert.strictEqual(
      toasts.activeToasts.length,
      0,
      "debounced retry does not show a save and close toast"
    );
  });

  test("Draft.get waits for a queued save on the same draftKey before fetching", async function (assert) {
    this.composer.set(
      "model",
      this.owner.lookup("service:store").createRecord("composer", {
        action: Composer.REPLY,
        composeState: Composer.OPEN,
        draftKey: "topic_99",
        draftSequence: 7,
        reply: "Version A",
      })
    );

    const saveRequests = [];
    const getRequests = [];
    let latestDraft = { reply: "Version A" };
    let latestSequence = 7;

    pretender.post(
      "/drafts.json",
      (request) => {
        saveRequests.push(request);
        const params = new URLSearchParams(request.requestBody);
        latestDraft = JSON.parse(params.get("data"));
        latestSequence = Number(params.get("sequence")) + 1;
        return response({ draft_sequence: latestSequence });
      },
      true
    );

    pretender.get("/drafts/topic_99.json", (request) => {
      getRequests.push(request);
      return response({
        draft: JSON.stringify(latestDraft),
        draft_sequence: latestSequence,
      });
    });

    pretender.get("/drafts/topic_other.json", () => {
      return response({
        draft: null,
        draft_sequence: 0,
      });
    });

    this.composer.collapse();
    await waitUntil(() => saveRequests.length === 1);

    this.composer.model.set("reply", "Version B");
    this.composer.saveAndCloseComposer();

    const reopenedDraftPromise = Draft.get("topic_99");
    const otherDraft = await Draft.get("topic_other");

    assert.strictEqual(
      otherDraft.draft_sequence,
      0,
      "fetches unrelated draft keys without waiting"
    );
    assert.strictEqual(
      getRequests.length,
      0,
      "waits while the initial autosave is still in flight"
    );

    pretender.resolve(saveRequests[0]);
    await waitUntil(() => saveRequests.length === 2);

    assert.strictEqual(
      getRequests.length,
      0,
      "still waits while the queued save is in flight"
    );

    pretender.resolve(saveRequests[1]);
    const reopenedDraft = await reopenedDraftPromise;
    await settled();

    assert.strictEqual(
      getRequests.length,
      1,
      "fetches the draft after the queued save completes"
    );
    assert.strictEqual(
      reopenedDraft.draft_sequence,
      9,
      "reads the updated draft sequence from the queued save"
    );
    assert.strictEqual(
      JSON.parse(reopenedDraft.draft).reply,
      "Version B",
      "reads the edits written by the queued save"
    );
  });

  test("UserDraftsStream#findItems and TopicFromParams wait for pending queued saves", async function (assert) {
    this.composer.set(
      "model",
      this.owner.lookup("service:store").createRecord("composer", {
        action: Composer.REPLY,
        composeState: Composer.OPEN,
        draftKey: "topic_105",
        draftSequence: 4,
        reply: "Version A",
        locale: "fr",
      })
    );

    const saveRequests = [];
    const listRequests = [];
    const draftGetRequests = [];
    let latestDraft = { reply: "Version A", locale: "fr" };
    let latestSequence = 4;

    pretender.post(
      "/drafts.json",
      (request) => {
        saveRequests.push(request);
        const params = new URLSearchParams(request.requestBody);
        latestDraft = JSON.parse(params.get("data"));
        latestSequence = Number(params.get("sequence")) + 1;
        return response({ draft_sequence: latestSequence });
      },
      true
    );

    pretender.get("/drafts.json", (request) => {
      listRequests.push(request);
      return response({
        drafts: [
          {
            draft_key: "topic_105",
            sequence: latestSequence,
            data: JSON.stringify(latestDraft),
            created_at: "2026-01-01T00:00:00.000Z",
          },
        ],
      });
    });

    pretender.get("/drafts/topic_105.json", (request) => {
      draftGetRequests.push(request);
      return response({
        draft: JSON.stringify(latestDraft),
        draft_sequence: latestSequence,
      });
    });

    this.composer.collapse();
    await waitUntil(() => saveRequests.length === 1);

    this.composer.model.set("reply", "Version B");
    this.composer.saveAndCloseComposer();

    const draftsStream = this.currentUser.userDraftsStream;
    draftsStream.reset();
    const listPromise = draftsStream.findItems(
      this.owner.lookup("service:site")
    );

    const store = this.owner.lookup("service:store");
    const nestedViewCache = this.owner.lookup("service:nested-view-cache");
    const nestedController = this.owner.lookup("controller:nested");
    const cachedTopic = store.createRecord("topic", {
      id: 105,
      slug: "topic-105",
      draft_key: "topic_105",
      draft: JSON.stringify({ reply: "Version A" }),
      draft_sequence: 4,
    });
    const opPost = store.createRecord("post", {
      id: 1051,
      post_number: 1,
      topic: cachedTopic,
    });
    opPost.topic = cachedTopic;
    nestedController.topic = cachedTopic;
    nestedController.opPost = opPost;
    nestedController.sort = "top";
    nestedController.rootNodes = [];
    nestedController.saveToCache({ postNumber: 1, offsetFromTop: 0 });
    nestedViewCache.useNextTransition();

    const route = this.owner.lookup("route:topic.from-params");
    route.siteSettings.nested_replies_enabled = true;
    let topicRefreshCount = 0;
    const fakeTopic = {
      id: 105,
      slug: "topic-105",
      postStream: {
        refresh() {
          topicRefreshCount += 1;
          return Promise.resolve({});
        },
      },
    };
    sinon.stub(route, "modelFor").withArgs("topic").returns(fakeTopic);
    const routePromise = route.model({}, {});

    assert.strictEqual(
      listRequests.length,
      0,
      "drafts list waits while the autosave is in flight"
    );
    assert.strictEqual(
      draftGetRequests.length,
      0,
      "cached nested topic draft refresh waits while the autosave is in flight"
    );

    pretender.resolve(saveRequests[0]);
    await waitUntil(() => saveRequests.length === 2);

    assert.strictEqual(
      listRequests.length,
      0,
      "drafts list still waits while the queued save is in flight"
    );
    assert.strictEqual(
      draftGetRequests.length,
      0,
      "cached nested topic draft refresh still waits while the queued save is in flight"
    );

    pretender.resolve(saveRequests[1]);
    const [, restoredDuringSave] = await Promise.all([
      listPromise,
      routePromise,
    ]);
    await settled();

    assert.strictEqual(
      listRequests.length,
      1,
      "fetches drafts list once the queued save finishes"
    );
    assert.strictEqual(
      draftsStream.content[0].sequence,
      6,
      "loads the updated draft sequence in the drafts stream"
    );
    assert.strictEqual(
      draftsStream.content[0].data.reply,
      "Version B",
      "loads the queued edits in the drafts stream"
    );
    assert.strictEqual(
      topicRefreshCount,
      0,
      "restores the cached nested topic without refetching the full topic"
    );
    assert.strictEqual(
      restoredDuringSave._nested.topic.draft_sequence,
      6,
      "refreshes the cached nested topic draft sequence after waiting on the queued save"
    );
    assert.strictEqual(
      JSON.parse(restoredDuringSave._nested.topic.draft).reply,
      "Version B",
      "refreshes the cached nested topic draft content after waiting on the queued save"
    );

    nestedController.saveToCache({ postNumber: 1, offsetFromTop: 0 });
    nestedViewCache.useNextTransition();
    const restoredAfterSave = await route.model({}, {});
    await settled();

    assert.strictEqual(
      topicRefreshCount,
      0,
      "keeps restoring the cached nested topic after the save settles"
    );
    assert.strictEqual(
      restoredAfterSave._nested.topic.draft_sequence,
      6,
      "refreshes stale cached draft sequence even when cached after the save settled"
    );
    assert.strictEqual(
      JSON.parse(restoredAfterSave._nested.topic.draft).reply,
      "Version B",
      "refreshes stale cached draft content even when cached after the save settled"
    );

    const restoredTopic = restoredAfterSave._nested.topic;
    await this.composer.open({
      draft: Draft.getLocal(restoredTopic.draft_key, restoredTopic.draft),
      draftKey: restoredTopic.draft_key,
      draftSequence: restoredTopic.draft_sequence,
      ignoreIfChanged: true,
      topic: restoredTopic,
    });

    assert.strictEqual(
      this.composer.model.reply,
      "Version B",
      "reopens the refreshed cached draft content in the composer"
    );
    assert.strictEqual(
      this.composer.model.locale,
      "fr",
      "preserves the saved locale when reopening a cached nested topic draft"
    );

    const reopenedSaves = [];
    pretender.post("/drafts.json", (request) => {
      const params = new URLSearchParams(request.requestBody);
      reopenedSaves.push(params);
      latestSequence = Number(params.get("sequence")) + 1;
      return response({ draft_sequence: latestSequence });
    });

    this.composer.model.set("reply", "Version C");
    await this.composer.model.saveDraft();

    assert.strictEqual(
      JSON.parse(reopenedSaves.at(-1).get("data")).locale,
      "fr",
      "persists the restored locale on subsequent saves after cache restore"
    );

    this.composer.close();
    nestedController.unsubscribe();
    nestedController.topic = null;
    nestedController.rootNodes = [];
  });

  test("reopening an edit draft preserves its saved locale and explicit locale removal over opts.post.locale", async function (assert) {
    const store = this.owner.lookup("service:store");
    const topic = store.createRecord("topic", {
      id: 110,
      slug: "topic-110",
      draft_key: "topic_110",
      draft_sequence: 2,
    });
    const post = store.createRecord("post", {
      id: 1101,
      post_number: 1,
      topic,
      raw: "Original English post",
      locale: "en",
    });

    const saveRequests = [];
    pretender.get("/posts/1101", () => {
      return response({
        id: 1101,
        topic_id: 110,
        post_number: 1,
        raw: "Original English post",
        locale: "en",
      });
    });
    pretender.post("/drafts.json", (request) => {
      const params = new URLSearchParams(request.requestBody);
      saveRequests.push(params);
      return response({ draft_sequence: Number(params.get("sequence")) + 1 });
    });

    await this.composer.open({
      action: Composer.EDIT,
      post,
      topic,
      draft: JSON.stringify({
        action: Composer.EDIT,
        postId: post.id,
        reply: "Edited French text",
        originalText: "Original English post",
        locale: "fr",
      }),
      draftKey: "topic_110",
      draftSequence: 2,
    });

    assert.strictEqual(
      this.composer.model.locale,
      "fr",
      "prefers the saved edit draft locale over opts.post.locale"
    );

    this.composer.model.set("reply", "Edited French text again");
    await this.composer.model.saveDraft();

    assert.strictEqual(
      JSON.parse(saveRequests.at(-1).get("data")).locale,
      "fr",
      "persists the saved edit draft locale on subsequent saves"
    );

    this.composer.close();

    await this.composer.open({
      action: Composer.EDIT,
      post,
      topic,
      draft: JSON.stringify({
        action: Composer.EDIT,
        postId: post.id,
        reply: "Edited text with cleared locale",
        originalText: "Original English post",
        locale: "",
      }),
      draftKey: "topic_110",
      draftSequence: 3,
    });

    assert.strictEqual(
      this.composer.model.locale,
      "",
      "preserves an explicit empty locale in the edit draft instead of falling back to opts.post.locale"
    );

    this.composer.close();
  });

  test("ComposerService#open ignores superseded async opens across loadDraft and ordinary edits", async function (assert) {
    const store = this.owner.lookup("service:store");
    const topic = store.createRecord("topic", {
      id: 110,
      slug: "topic-110",
      draft_key: "topic_110",
      draft_sequence: 2,
    });
    const post = store.createRecord("post", {
      id: 1101,
      post_number: 1,
      topic,
      raw: "Original English post",
      locale: "en",
    });

    const delayedPostGets = [];
    pretender.get(
      "/posts/1101",
      (request) => {
        delayedPostGets.push(request);
        return response({
          id: 1101,
          topic_id: 110,
          post_number: 1,
          raw: "Original English post",
          locale: "en",
        });
      },
      true
    );

    const openEditDraftPromise = this.composer.open({
      action: Composer.EDIT,
      topic,
      draft: JSON.stringify({
        action: Composer.EDIT,
        postId: post.id,
        reply: "Delayed edit draft",
        originalText: "Original English post",
      }),
      draftKey: "topic_110",
      draftSequence: 3,
    });
    await waitUntil(() => delayedPostGets.length === 1);

    this.composer.set(
      "model",
      store.createRecord("composer", {
        action: Composer.CREATE_TOPIC,
        composeState: Composer.OPEN,
        draftKey: "new_topic_99",
        draftSequence: 0,
        title: "New topic opened during post fetch",
        reply: "",
      })
    );

    pretender.resolve(delayedPostGets[0]);
    await openEditDraftPromise;

    assert.strictEqual(
      this.composer.model.draftKey,
      "new_topic_99",
      "does not install a delayed loadDraft model over a newer composer"
    );
    assert.strictEqual(
      this.composer.model.title,
      "New topic opened during post fetch",
      "preserves the newer composer title when loadDraft settles late"
    );

    this.composer.close();

    const topicB = store.createRecord("topic", {
      id: 111,
      slug: "topic-111",
      draft_key: "topic_111",
      draft_sequence: 1,
    });
    const postB = store.createRecord("post", {
      id: 1111,
      post_number: 1,
      topic: topicB,
      raw: "Topic B post",
    });

    const overlapPostGetsA = [];
    const overlapPostGetsB = [];
    pretender.get(
      "/posts/1101",
      (request) => {
        overlapPostGetsA.push(request);
        return response({
          id: 1101,
          topic_id: 110,
          post_number: 1,
          raw: "Original English post",
          locale: "en",
        });
      },
      true
    );
    pretender.get(
      "/posts/1111",
      (request) => {
        overlapPostGetsB.push(request);
        return response({
          id: 1111,
          topic_id: 111,
          post_number: 1,
          raw: "Topic B post",
        });
      },
      true
    );

    const openAFirst = this.composer.open({
      action: Composer.EDIT,
      topic,
      draft: JSON.stringify({
        action: Composer.EDIT,
        postId: post.id,
        reply: "Draft A",
        originalText: "Original English post",
      }),
      draftKey: "topic_110",
      draftSequence: 3,
    });
    await waitUntil(() => overlapPostGetsA.length === 1);

    const openBSecond = this.composer.open({
      action: Composer.EDIT,
      topic: topicB,
      draft: JSON.stringify({
        action: Composer.EDIT,
        postId: postB.id,
        reply: "Draft B",
        originalText: "Topic B post",
      }),
      draftKey: "topic_111",
      draftSequence: 1,
    });
    await waitUntil(() => overlapPostGetsB.length === 1);

    pretender.resolve(overlapPostGetsA[0]);
    await openAFirst;
    assert.strictEqual(
      this.composer.model,
      null,
      "ignores older overlapping loadDraft when it resolves before the newer open"
    );

    pretender.resolve(overlapPostGetsB[0]);
    await openBSecond;
    assert.strictEqual(
      this.composer.model.draftKey,
      "topic_111",
      "installs the newer overlapping loadDraft when older resolves first"
    );
    assert.strictEqual(
      this.composer.model.reply,
      "Draft B",
      "restores the newer draft content when older resolves first"
    );

    this.composer.close();

    const openASecondOrder = this.composer.open({
      action: Composer.EDIT,
      topic,
      draft: JSON.stringify({
        action: Composer.EDIT,
        postId: post.id,
        reply: "Draft A",
        originalText: "Original English post",
      }),
      draftKey: "topic_110",
      draftSequence: 3,
    });
    await waitUntil(() => overlapPostGetsA.length === 2);

    const openBSecondOrder = this.composer.open({
      action: Composer.EDIT,
      topic: topicB,
      draft: JSON.stringify({
        action: Composer.EDIT,
        postId: postB.id,
        reply: "Draft B",
        originalText: "Topic B post",
      }),
      draftKey: "topic_111",
      draftSequence: 1,
    });
    await waitUntil(() => overlapPostGetsB.length === 2);

    pretender.resolve(overlapPostGetsB[1]);
    await openBSecondOrder;
    pretender.resolve(overlapPostGetsA[1]);
    await openASecondOrder;

    assert.strictEqual(
      this.composer.model.draftKey,
      "topic_111",
      "keeps the newer overlapping loadDraft when newer resolves first"
    );
    assert.strictEqual(
      this.composer.model.reply,
      "Draft B",
      "keeps the newer draft content when newer resolves first"
    );

    this.composer.close();

    this.composer.set(
      "model",
      store.createRecord("composer", {
        action: Composer.CREATE_TOPIC,
        composeState: Composer.DRAFT,
        draftKey: "new_topic_minimized",
        draftSequence: 0,
        reply: "",
      })
    );
    const openOverMinimized = this.composer.open({
      action: Composer.EDIT,
      topic,
      draft: JSON.stringify({
        action: Composer.EDIT,
        postId: post.id,
        reply: "Draft over minimized clean composer",
        originalText: "Original English post",
      }),
      draftKey: "topic_110",
      draftSequence: 3,
    });
    await waitUntil(() => overlapPostGetsA.length === 3);
    pretender.resolve(overlapPostGetsA[2]);
    await openOverMinimized;

    assert.strictEqual(
      this.composer.model.draftKey,
      "topic_110",
      "opens a draft after closing a minimized clean composer for another draft key"
    );
    assert.strictEqual(
      this.composer.model.reply,
      "Draft over minimized clean composer",
      "restores draft content after closing a minimized clean composer"
    );

    this.composer.close();

    const ordinaryEditFirst = this.composer.open({
      action: Composer.EDIT,
      post,
      topic,
      draftKey: "topic_110",
      draftSequence: 3,
    });
    await waitUntil(() => overlapPostGetsA.length === 4);

    const draftSecond = this.composer.open({
      action: Composer.EDIT,
      topic: topicB,
      draft: JSON.stringify({
        action: Composer.EDIT,
        postId: postB.id,
        reply: "Newer draft over ordinary edit",
        originalText: "Topic B post",
      }),
      draftKey: "topic_111",
      draftSequence: 1,
    });
    await waitUntil(() => overlapPostGetsB.length === 3);

    pretender.resolve(overlapPostGetsA[3]);
    await ordinaryEditFirst;
    assert.strictEqual(
      this.composer.model,
      null,
      "ignores an older ordinary edit when it resolves before a newer draft open"
    );

    pretender.resolve(overlapPostGetsB[2]);
    await draftSecond;
    assert.strictEqual(
      this.composer.model.draftKey,
      "topic_111",
      "installs the newer draft when an older ordinary edit resolves first"
    );
    assert.strictEqual(
      this.composer.model.reply,
      "Newer draft over ordinary edit",
      "restores the newer draft content when an older ordinary edit resolves first"
    );

    this.composer.close();

    const ordinaryEditSecondOrder = this.composer.open({
      action: Composer.EDIT,
      post,
      topic,
      draftKey: "topic_110",
      draftSequence: 3,
    });
    await waitUntil(() => overlapPostGetsA.length === 5);

    const draftSecondOrder = this.composer.open({
      action: Composer.EDIT,
      topic: topicB,
      draft: JSON.stringify({
        action: Composer.EDIT,
        postId: postB.id,
        reply: "Newer draft resolving first",
        originalText: "Topic B post",
      }),
      draftKey: "topic_111",
      draftSequence: 1,
    });
    await waitUntil(() => overlapPostGetsB.length === 4);

    pretender.resolve(overlapPostGetsB[3]);
    await draftSecondOrder;
    pretender.resolve(overlapPostGetsA[4]);
    await ordinaryEditSecondOrder;

    assert.strictEqual(
      this.composer.model.draftKey,
      "topic_111",
      "keeps the newer draft when an older ordinary edit resolves second"
    );
    assert.strictEqual(
      this.composer.model.reply,
      "Newer draft resolving first",
      "keeps the newer draft content when an older ordinary edit resolves second"
    );

    this.composer.close();

    this.composer.set(
      "model",
      store.createRecord("composer", {
        action: Composer.REPLY,
        composeState: Composer.OPEN,
        draftKey: "topic_clean_existing",
        draftSequence: 0,
        reply: "",
      })
    );

    const cleanOrdinaryA = this.composer.open({
      action: Composer.EDIT,
      post,
      topic,
      draftKey: "topic_110",
      draftSequence: 3,
      locale: "en",
    });
    await waitUntil(() => overlapPostGetsA.length === 6);

    const cleanOrdinaryB = this.composer.open({
      action: Composer.EDIT,
      post: postB,
      topic: topicB,
      draftKey: "topic_111",
      draftSequence: 1,
      locale: "ja",
    });
    await waitUntil(() => overlapPostGetsB.length === 5);

    pretender.resolve(overlapPostGetsB[4]);
    await cleanOrdinaryB;
    pretender.resolve(overlapPostGetsA[5]);
    await cleanOrdinaryA;

    assert.strictEqual(
      this.composer.model.draftKey,
      "topic_111",
      "keeps the newer ordinary edit over an existing clean composer"
    );
    assert.strictEqual(
      this.composer.model.post.id,
      postB.id,
      "does not let the superseded ordinary edit mutate the active model's post"
    );
    assert.strictEqual(
      this.composer.model.reply,
      "Topic B post",
      "does not let the superseded ordinary edit overwrite the active model's reply"
    );
    assert.strictEqual(
      this.composer.model.locale,
      "ja",
      "preserves the newer ordinary edit's locale"
    );

    this.composer.close();
  });

  test("ComposerService#open preserves edits, layout, options, and autosave across abandoned, failed, and reused opens", async function (assert) {
    const store = this.owner.lookup("service:store");
    const appEvents = this.owner.lookup("service:app-events");
    const topic = store.createRecord("topic", {
      id: 115,
      slug: "topic-115",
      draft_key: "topic_115",
      draft_sequence: 2,
    });
    const post = store.createRecord("post", {
      id: 1151,
      post_number: 1,
      topic,
      raw: "Original English post",
      locale: "en",
    });

    const postGets = [];
    let failNextPostGet = false;
    pretender.get(
      "/posts/1151",
      (request) => {
        postGets.push(request);
        if (failNextPostGet) {
          return [500, {}, {}];
        }
        return response({
          id: 1151,
          topic_id: 115,
          post_number: 1,
          raw: "Original English post",
          locale: "en",
        });
      },
      true
    );

    const abandonedAutoSaves = [];
    pretender.post("/drafts.json", (request) => {
      abandonedAutoSaves.push(new URLSearchParams(request.requestBody));
      return response({ draft_sequence: abandonedAutoSaves.length });
    });

    this.composer.selectedTranslationLocale = "ja";
    this.composer.set(
      "model",
      store.createRecord("composer", {
        action: Composer.REPLY,
        composeState: Composer.OPEN,
        draftKey: "topic_whisper_reply",
        draftSequence: 0,
        reply: "",
        whisper: true,
      })
    );

    const editDuringTyping = this.composer.open({
      action: Composer.EDIT,
      post,
      topic,
      draftKey: "topic_115",
      draftSequence: 3,
    });
    await waitUntil(() => postGets.length === 1);

    this.composer.model.set("reply", "Typed while edit was loading");
    pretender.resolve(postGets[0]);
    await editDuringTyping;

    assert.strictEqual(
      this.composer.model.draftKey,
      "topic_whisper_reply",
      "does not replace a composer the user edited while an async edit was loading"
    );
    assert.strictEqual(
      this.composer.model.reply,
      "Typed while edit was loading",
      "preserves text typed while an async edit was loading"
    );
    assert.true(
      this.composer.model.whisper,
      "preserves whisper on the surviving composer when an async edit is abandoned"
    );
    assert.strictEqual(
      this.composer.selectedTranslationLocale,
      "ja",
      "preserves service composer state when an async edit is abandoned"
    );
    assert.false(
      this.composer.skipAutoSave,
      "restores autosave after abandoning an async edit over a newly edited composer"
    );

    await waitUntil(() => abandonedAutoSaves.length === 1, { timeout: 4000 });
    assert.strictEqual(
      abandonedAutoSaves[0].get("draft_key"),
      "topic_whisper_reply",
      "persists text typed during loading via automatic draft save without further typing"
    );
    assert.strictEqual(
      JSON.parse(abandonedAutoSaves[0].get("data")).reply,
      "Typed while edit was loading",
      "autosaves the text typed while the abandoned async edit was loading"
    );

    this.composer.close();

    let composerOpenEvents = 0;
    const onComposerOpen = () => {
      composerOpenEvents += 1;
    };
    appEvents.on("composer:open", onComposerOpen);

    this.composer.set(
      "model",
      store.createRecord("composer", {
        action: Composer.REPLY,
        composeState: Composer.OPEN,
        draftKey: "topic_failed_edit_reply",
        draftSequence: 0,
        reply: "",
      })
    );

    failNextPostGet = true;
    const failedEditPromise = this.composer.open({
      action: Composer.EDIT,
      post,
      topic,
      draftKey: "topic_115",
      draftSequence: 3,
    });
    await waitUntil(() => postGets.length === 2);

    this.composer.model.set("reply", "Typed before edit request failed");
    pretender.resolve(postGets[1]);
    await assert.rejects(
      failedEditPromise,
      "propagates post fetch failure from composer.open"
    );
    failNextPostGet = false;

    assert.strictEqual(
      composerOpenEvents,
      0,
      "does not emit composer:open when the post request fails"
    );
    assert.strictEqual(
      this.composer.model.reply,
      "Typed before edit request failed",
      "retains text typed before the edit request failed"
    );
    assert.false(
      this.composer.skipAutoSave,
      "restores skipAutoSave when the post request fails"
    );

    await waitUntil(() => abandonedAutoSaves.length === 2, { timeout: 4000 });
    assert.strictEqual(
      abandonedAutoSaves[1].get("draft_key"),
      "topic_failed_edit_reply",
      "schedules autosave for text typed before an async edit fails"
    );

    appEvents.off("composer:open", onComposerOpen);
    this.composer.close();

    this.composer.set(
      "model",
      store.createRecord("composer", {
        action: Composer.REPLY,
        composeState: Composer.OPEN,
        draftKey: "topic_layout_open",
        draftSequence: 0,
        reply: "",
      })
    );
    this.composer.model.composeStateChanged();
    assert.true(
      document.documentElement.classList.contains("composer-open"),
      "setup confirms document has composer-open class"
    );

    const abandonedDraftLoad = this.composer.open({
      action: Composer.EDIT,
      topic,
      draft: JSON.stringify({
        action: Composer.EDIT,
        postId: post.id,
        reply: "Loaded draft body",
        originalText: "Original English post",
      }),
      draftKey: "topic_115",
      draftSequence: 3,
    });
    await waitUntil(() => postGets.length === 3);

    assert.true(
      document.documentElement.classList.contains("composer-open"),
      "preserves composer-open layout class while a replacement draft loads"
    );

    this.composer.model.set("reply", "Typed during draft load");
    pretender.resolve(postGets[2]);
    await abandonedDraftLoad;

    assert.true(
      document.documentElement.classList.contains("composer-open"),
      "retains composer-open layout class after abandoning a draft load"
    );
    this.composer.close();

    const reusedReply = store.createRecord("composer", {
      action: Composer.REPLY,
      composeState: Composer.OPEN,
      draftKey: "topic_115",
      draftSequence: 0,
      reply: "",
    });
    this.composer.set("model", reusedReply);

    let localeObservedDuringOpen = null;
    const originalOpen = reusedReply.open.bind(reusedReply);
    reusedReply.open = (opts) => {
      localeObservedDuringOpen = this.composer.selectedTranslationLocale;
      return originalOpen(opts);
    };

    await this.composer.open({
      action: Composer.ADD_TRANSLATION,
      draftKey: "translation",
      post,
      topic,
      selectedTranslationLocale: "fr",
    });

    assert.strictEqual(
      localeObservedDuringOpen,
      "fr",
      "applies selectedTranslationLocale synchronously before model.open when reusing a clean composer"
    );
    assert.strictEqual(
      this.composer.selectedTranslationLocale,
      "fr",
      "keeps selectedTranslationLocale set after opening translation composer"
    );

    this.composer.close();
  });

  test("a rejected save on the same draftKey does not clear an in-flight save from Draft.hasPendingSave", async function (assert) {
    this.composer.set(
      "model",
      this.owner.lookup("service:store").createRecord("composer", {
        action: Composer.REPLY,
        composeState: Composer.OPEN,
        draftKey: "topic_106",
        draftSequence: 2,
        reply: "Version A",
      })
    );

    const saveRequests = [];
    const getRequests = [];
    let latestDraft = { reply: "Version A" };
    let latestSequence = 2;

    pretender.post(
      "/drafts.json",
      (request) => {
        saveRequests.push(request);
        const params = new URLSearchParams(request.requestBody);
        latestDraft = JSON.parse(params.get("data"));
        latestSequence = Number(params.get("sequence")) + 1;
        return response({ draft_sequence: latestSequence });
      },
      true
    );

    pretender.get("/drafts/topic_106.json", (request) => {
      getRequests.push(request);
      return response({
        draft: JSON.stringify(latestDraft),
        draft_sequence: latestSequence,
      });
    });

    this.composer.collapse();
    await waitUntil(() => saveRequests.length === 1);

    this.composer.model.set("reply", "Version B");
    this.composer.saveAndCloseComposer();

    this.composer.set(
      "model",
      this.owner.lookup("service:store").createRecord("composer", {
        action: Composer.REPLY,
        composeState: Composer.OPEN,
        draftKey: "topic_106",
        draftSequence: 2,
        reply: "",
      })
    );
    this.composer._saveDraft();
    await Promise.resolve();
    await Promise.resolve();

    assert.true(
      Draft.hasPendingSave("topic_106"),
      "keeps tracking the original queued save after a rejected save settles"
    );
    assert.false(
      Draft.hasSavedKey("topic_106"),
      "does not mark the key saved when only a rejected save has settled"
    );

    const draftPromise = Draft.get("topic_106");
    await Promise.resolve();

    assert.strictEqual(
      getRequests.length,
      0,
      "Draft.get still waits for the original queued save"
    );

    pretender.resolve(saveRequests[0]);
    await waitUntil(() => saveRequests.length === 2);
    pretender.resolve(saveRequests[1]);

    const draftData = await draftPromise;
    await settled();

    assert.strictEqual(draftData.draft_sequence, 4);
    assert.strictEqual(JSON.parse(draftData.draft).reply, "Version B");
    assert.false(
      Draft.hasPendingSave("topic_106"),
      "clears pending state once all saves for the key complete"
    );
    assert.true(
      Draft.hasSavedKey("topic_106"),
      "marks the key saved once a save succeeds"
    );
  });

  test("NestedController#replyToPost waits for pending saves, preserves locale, and does not restore discarded text", async function (assert) {
    const store = this.owner.lookup("service:store");
    const topic = store.createRecord("topic", {
      id: 107,
      slug: "topic-107",
      draft_key: "topic_107",
      draft_sequence: 0,
      details: { can_create_post: true },
    });
    const firstPost = store.createRecord("post", {
      id: 1072,
      post_number: 2,
      topic,
    });
    firstPost.topic = topic;
    const secondPost = store.createRecord("post", {
      id: 1073,
      post_number: 3,
      topic,
    });
    secondPost.topic = topic;

    const nestedController = this.owner.lookup("controller:nested");
    nestedController.topic = topic;

    this.composer.set(
      "model",
      store.createRecord("composer", {
        action: Composer.REPLY,
        composeState: Composer.OPEN,
        draftKey: "topic_107",
        draftSequence: 0,
        topic,
        post: firstPost,
        reply: "Initial nested draft",
        locale: "fr",
      })
    );

    const saveRequests = [];
    const getRequests = [];
    const deleteRequests = [];
    let latestDraft = { reply: "Initial nested draft", locale: "fr" };
    let latestSequence = 0;

    pretender.post(
      "/drafts.json",
      (request) => {
        saveRequests.push(request);
        const params = new URLSearchParams(request.requestBody);
        latestDraft = JSON.parse(params.get("data"));
        latestSequence = saveRequests.length === 1 ? 0 : 1;
        return response({ draft_sequence: latestSequence });
      },
      true
    );

    pretender.get("/drafts/topic_107.json", (request) => {
      getRequests.push(request);
      return response({
        draft: latestDraft ? JSON.stringify(latestDraft) : null,
        draft_sequence: latestSequence,
      });
    });

    pretender.delete("/drafts/topic_107.json", (request) => {
      deleteRequests.push(request);
      latestDraft = null;
      return response({ success: "OK" });
    });

    this.composer.collapse();
    await waitUntil(() => saveRequests.length === 1);

    this.composer.model.set("reply", "Updated nested draft");
    this.composer.saveAndCloseComposer();

    const replyPromise = nestedController.replyToPost(firstPost);
    await Promise.resolve();

    assert.strictEqual(
      getRequests.length,
      0,
      "waits for pending saves before fetching the draft"
    );

    pretender.resolve(saveRequests[0]);
    await waitUntil(() => saveRequests.length === 2);
    pretender.resolve(saveRequests[1]);
    await replyPromise;

    assert.strictEqual(
      this.composer.model.draftSequence,
      1,
      "restores the updated draft sequence from Draft.get"
    );
    assert.strictEqual(
      this.composer.model.reply,
      "Updated nested draft",
      "restores the updated draft reply from Draft.get"
    );
    assert.strictEqual(
      this.composer.model.locale,
      "fr",
      "preserves the saved locale when reopening a nested reply"
    );
    assert.strictEqual(
      this.composer.model.post,
      firstPost,
      "preserves the reply target post"
    );

    const followUpSaves = [];
    pretender.post("/drafts.json", (request) => {
      const params = new URLSearchParams(request.requestBody);
      followUpSaves.push(params);
      latestDraft = JSON.parse(params.get("data"));
      latestSequence = Number(params.get("sequence")) + 1;
      return response({ draft_sequence: latestSequence });
    });

    this.composer.model.set("reply", "Updated nested draft with locale");
    await this.composer.model.saveDraft();

    assert.strictEqual(
      JSON.parse(followUpSaves.at(-1).get("data")).locale,
      "fr",
      "keeps the restored locale on subsequent saves"
    );

    const modalService = this.owner.lookup("service:modal");
    const modalStub = sinon.stub(modalService, "show").callsFake((_, opts) => {
      return opts.model.onDestroyDraft();
    });

    const getCountBeforeDiscard = getRequests.length;
    await nestedController.replyToPost(secondPost);

    assert.true(modalStub.calledOnce, "prompts to discard the open reply");
    assert.strictEqual(
      getRequests.length,
      getCountBeforeDiscard,
      "skips preloading Draft.get when the composer already holds the same draftKey"
    );
    assert.strictEqual(
      deleteRequests.length,
      1,
      "deletes the discarded draft on the server"
    );
    assert.strictEqual(
      this.composer.model.post,
      secondPost,
      "opens the composer for the newly selected post"
    );
    assert.strictEqual(
      this.composer.model.reply,
      "",
      "does not restore discarded text after confirming discard"
    );
    assert.strictEqual(
      this.composer.model.draftSequence,
      latestSequence,
      "keeps the latest draft sequence after discarding"
    );

    this.composer.close();

    const overlappingGets = [];
    latestDraft = { reply: "Overlap saved draft", locale: "fr" };
    pretender.get(
      "/drafts/topic_107.json",
      (request) => {
        overlappingGets.push(request);
        return response({
          draft: JSON.stringify(latestDraft),
          draft_sequence: latestSequence,
        });
      },
      true
    );

    const firstOverlapPromise = nestedController.replyToPost(firstPost);
    await waitUntil(() => overlappingGets.length === 1);
    const secondOverlapPromise = nestedController.replyToPost(secondPost);
    await waitUntil(() => overlappingGets.length === 2);

    pretender.resolve(overlappingGets[0]);
    await firstOverlapPromise;

    assert.strictEqual(
      this.composer.model,
      null,
      "ignores a superseded reply request when a newer reply click is in flight"
    );

    pretender.resolve(overlappingGets[1]);
    await secondOverlapPromise;

    assert.strictEqual(
      this.composer.model.post,
      secondPost,
      "opens the composer for the latest overlapping reply click"
    );
    assert.strictEqual(
      this.composer.model.reply,
      "Overlap saved draft",
      "restores the draft for the latest overlapping reply click"
    );

    this.composer.close();
    const externalOpenGets = [];
    pretender.get(
      "/drafts/topic_107.json",
      (request) => {
        externalOpenGets.push(request);
        return response({
          draft: JSON.stringify(latestDraft),
          draft_sequence: latestSequence,
        });
      },
      true
    );

    const externalRacePromise = nestedController.replyToPost(secondPost);
    await waitUntil(() => externalOpenGets.length === 1);

    this.composer.set(
      "model",
      store.createRecord("composer", {
        action: Composer.REPLY,
        composeState: Composer.OPEN,
        draftKey: "topic_107",
        draftSequence: latestSequence,
        topic,
        post: firstPost,
        reply: "Opened while fetching",
      })
    );

    pretender.resolve(externalOpenGets[0]);
    await externalRacePromise;

    assert.strictEqual(
      this.composer.model.post,
      secondPost,
      "switches to the requested post after confirming discard when composer opened mid-fetch"
    );
    assert.strictEqual(
      this.composer.model.reply,
      "",
      "does not restore preloaded draft text when the composer took ownership mid-fetch"
    );

    this.composer.close();
    const otherDraftGets = [];
    pretender.get(
      "/drafts/topic_107.json",
      (request) => {
        otherDraftGets.push(request);
        return response({
          draft: JSON.stringify(latestDraft),
          draft_sequence: latestSequence,
        });
      },
      true
    );

    const delayedReplyPromise = nestedController.replyToPost(firstPost);
    await waitUntil(() => otherDraftGets.length === 1);

    this.composer.set(
      "model",
      store.createRecord("composer", {
        action: Composer.CREATE_TOPIC,
        composeState: Composer.OPEN,
        draftKey: "new_topic_99",
        draftSequence: 0,
        title: "New topic started mid-fetch",
        reply: "",
      })
    );

    pretender.resolve(otherDraftGets[0]);
    await delayedReplyPromise;

    assert.strictEqual(
      this.composer.model.draftKey,
      "new_topic_99",
      "ignores a delayed nested reply response after a different composer opened"
    );
    assert.strictEqual(
      this.composer.model.title,
      "New topic started mid-fetch",
      "preserves the title of the newer composer"
    );

    this.composer.close();
    const failingGets = [];
    pretender.get(
      "/drafts/topic_107.json",
      (request) => {
        failingGets.push(request);
        return response(500, { errors: ["Internal Server Error"] });
      },
      true
    );

    const dialogAlertStub = sinon.stub(
      this.owner.lookup("service:dialog"),
      "alert"
    );
    const failedOverlapPromise = nestedController.replyToPost(firstPost);
    await waitUntil(() => failingGets.length === 1);

    nestedController.topic = null;
    pretender.resolve(failingGets[0]);
    await failedOverlapPromise;

    assert.true(
      dialogAlertStub.notCalled,
      "does not show an error dialog when a stale nested Draft.get fails"
    );

    this.composer.close();
    nestedController.unsubscribe();
    nestedController.topic = null;
  });

  test("NestedController#replyToPost protects active and saved edit drafts before opening a reply", async function (assert) {
    const store = this.owner.lookup("service:store");
    const nestedController = this.owner.lookup("controller:nested");
    const dialog = this.owner.lookup("service:dialog");
    const dialogAlertStub = sinon.stub(dialog, "alert");
    const modalService = this.owner.lookup("service:modal");

    const topic = store.createRecord("topic", {
      id: 112,
      slug: "topic-112",
      title: "Original nested topic title",
      draft_key: "topic_112",
      draft_sequence: 0,
      details: { can_create_post: true },
    });
    const firstPost = store.createRecord("post", {
      id: 1121,
      post_number: 1,
      topic,
      raw: "First post body",
    });
    const secondPost = store.createRecord("post", {
      id: 1122,
      post_number: 2,
      topic,
    });
    firstPost.topic = topic;
    secondPost.topic = topic;
    nestedController.topic = topic;

    let serverDraft = {
      draft: JSON.stringify({
        action: Composer.EDIT,
        postId: firstPost.id,
        reply: "Saved edit draft body",
      }),
      draft_sequence: 0,
    };
    let draftGetCount = 0;
    pretender.get("/drafts/topic_112.json", () => {
      draftGetCount += 1;
      return response(serverDraft);
    });

    const editDeleteParams = [];
    let deleteBehavior = "delete";
    pretender.delete("/drafts/topic_112.json", (request) => {
      editDeleteParams.push(new URLSearchParams(request.requestBody));
      if (deleteBehavior === "error") {
        return [500, {}, {}];
      }
      if (deleteBehavior === "delete") {
        serverDraft = { draft: null, draft_sequence: 0 };
      } else if (deleteBehavior === "out-of-sequence") {
        serverDraft = {
          draft: JSON.stringify({
            action: Composer.EDIT,
            postId: firstPost.id,
            reply: "Newer edit saved in another tab",
          }),
          draft_sequence: 1,
        };
      }
      return response({ success: "OK" });
    });

    let nextModalAction = "cancel";
    const modalStub = sinon
      .stub(modalService, "show")
      .callsFake(async (_modal, { model }) => {
        if (nextModalAction === "confirm") {
          await Promise.resolve(model.onDestroyDraft()).catch(() => {});
        } else if (nextModalAction === "stale-confirm") {
          this.composer.set(
            "model",
            store.createRecord("composer", {
              action: Composer.CREATE_TOPIC,
              composeState: Composer.OPEN,
              draftKey: "new_topic_during_modal",
              draftSequence: 0,
              title: "Opened during modal",
              reply: "",
            })
          );
          await model.onDestroyDraft();
        } else {
          await model.onCancelDiscard();
        }
      });

    this.composer.set(
      "model",
      store.createRecord("composer", {
        action: Composer.EDIT,
        composeState: Composer.OPEN,
        draftKey: "topic_112",
        draftSequence: 0,
        topic,
        post: firstPost,
        title: "Updated nested topic title",
        originalTitle: "Original nested topic title",
        reply: "First post body",
        originalText: "First post body",
      })
    );
    assert.false(
      this.composer.model.replyDirty,
      "setup confirms replyDirty is false for title-only edit"
    );
    assert.true(
      this.composer.model.anyDirty,
      "setup confirms anyDirty is true for title-only edit"
    );

    nextModalAction = "cancel";
    await nestedController.replyToPost(secondPost);

    assert.true(
      modalStub.calledOnce,
      "prompts before replacing an active title-only edit composer"
    );
    assert.strictEqual(
      this.composer.model.action,
      Composer.EDIT,
      "preserves the active title-only edit composer when discard is canceled"
    );
    assert.strictEqual(
      editDeleteParams.length,
      0,
      "does not delete the active edit draft when canceled"
    );

    nextModalAction = "confirm";
    await nestedController.replyToPost(secondPost);

    assert.strictEqual(
      this.composer.model.action,
      Composer.REPLY,
      "opens the reply composer after confirming discard of the active title-only edit"
    );
    assert.strictEqual(
      editDeleteParams.length,
      1,
      "deletes the discarded active edit draft after confirmation"
    );
    this.composer.close();

    serverDraft = {
      draft: JSON.stringify({
        action: Composer.EDIT,
        postId: firstPost.id,
        reply: "Hidden nested edit draft",
      }),
      draft_sequence: 0,
    };
    this.composer.set(
      "model",
      store.createRecord("composer", {
        action: Composer.CREATE_TOPIC,
        composeState: Composer.OPEN,
        draftKey: "new_topic_other",
        draftSequence: 0,
        title: "Other unsaved topic",
        reply: "Other unsaved body",
      })
    );
    draftGetCount = 0;
    modalStub.resetHistory();
    nextModalAction = "cancel";

    await nestedController.replyToPost(secondPost);

    assert.true(
      modalStub.calledOnce,
      "prompts for the visible unsaved composer first"
    );
    assert.strictEqual(
      draftGetCount,
      0,
      "does not fetch or delete the hidden nested edit draft when canceling the visible composer prompt"
    );
    assert.strictEqual(
      editDeleteParams.length,
      1,
      "sends no DELETE for the hidden nested edit draft when canceling the visible composer prompt"
    );
    assert.strictEqual(
      this.composer.model.draftKey,
      "new_topic_other",
      "keeps the visible composer intact when its discard prompt is canceled"
    );

    pretender.delete("/drafts/new_topic_other.json", () => [500, {}, {}]);
    modalStub.resetHistory();
    nextModalAction = "confirm";

    await nestedController.replyToPost(secondPost);

    assert.true(
      modalStub.calledOnce,
      "does not show the hidden edit draft prompt when canceling the visible composer fails"
    );
    assert.strictEqual(
      draftGetCount,
      0,
      "does not fetch the hidden nested edit draft when canceling the visible composer fails"
    );
    assert.strictEqual(
      this.composer.model.draftKey,
      "new_topic_other",
      "keeps the visible composer intact when its draft deletion fails"
    );
    this.composer.close();

    const delayedEditGets = [];
    pretender.get(
      "/drafts/topic_112.json",
      (request) => {
        delayedEditGets.push(request);
        return response({ draft: null, draft_sequence: 0 });
      },
      true
    );

    const delayedOverTitleEdit = nestedController.replyToPost(secondPost);
    await waitUntil(() => delayedEditGets.length === 1);

    this.composer.set(
      "model",
      store.createRecord("composer", {
        action: Composer.EDIT,
        composeState: Composer.OPEN,
        draftKey: "topic_112",
        draftSequence: 0,
        topic,
        post: firstPost,
        title: "Title edited mid-fetch",
        originalTitle: "Original nested topic title",
        reply: "First post body",
        originalText: "First post body",
      })
    );

    pretender.resolve(delayedEditGets[0]);
    await delayedOverTitleEdit;

    assert.strictEqual(
      this.composer.model.action,
      Composer.EDIT,
      "does not replace a title-only edit composer opened under the same draftKey mid-fetch"
    );
    assert.strictEqual(
      this.composer.model.title,
      "Title edited mid-fetch",
      "preserves the mid-fetch title edit"
    );
    this.composer.close();

    this.composer.set(
      "model",
      store.createRecord("composer", {
        action: Composer.CREATE_TOPIC,
        composeState: Composer.OPEN,
        draftKey: "new_topic_clean_during_nested_fetch",
        draftSequence: 0,
        title: "",
        reply: "",
      })
    );
    const delayedOverCleanComposerTitle =
      nestedController.replyToPost(secondPost);
    await waitUntil(() => delayedEditGets.length === 2);

    this.composer.model.set("title", "Title typed on existing composer");
    pretender.resolve(delayedEditGets[1]);
    await delayedOverCleanComposerTitle;

    assert.strictEqual(
      this.composer.model.draftKey,
      "new_topic_clean_during_nested_fetch",
      "ignores delayed nested reply when the user typed a title into an existing clean composer"
    );
    assert.strictEqual(
      this.composer.model.title,
      "Title typed on existing composer",
      "preserves a title typed into an existing clean composer during nested Draft.get"
    );
    this.composer.close();

    const postGetsForRace = [];
    pretender.get(
      `/posts/${firstPost.id}`,
      (request) => {
        postGetsForRace.push(request);
        return response({
          id: firstPost.id,
          topic_id: topic.id,
          post_number: 1,
          raw: "First post body",
        });
      },
      true
    );

    const olderNestedReplyPromise = nestedController.replyToPost(secondPost);
    await waitUntil(() => delayedEditGets.length === 3);

    const newerEditPromise = this.composer.open({
      action: Composer.EDIT,
      post: firstPost,
      topic,
      draftKey: "topic_112",
      draftSequence: 0,
    });
    await waitUntil(() => postGetsForRace.length === 1);

    pretender.resolve(delayedEditGets[2]);
    await olderNestedReplyPromise;
    assert.strictEqual(
      this.composer.model,
      null,
      "ignores an older nested reply whose Draft.get resolves after a newer edit open started"
    );

    pretender.resolve(postGetsForRace[0]);
    await newerEditPromise;
    assert.strictEqual(
      this.composer.model.action,
      Composer.EDIT,
      "installs the newer edit after rejecting the older nested reply"
    );
    assert.strictEqual(
      this.composer.model.post.id,
      firstPost.id,
      "opens the newer edit target post instead of the older nested reply"
    );
    this.composer.close();

    pretender.get("/drafts/topic_112.json", () => {
      draftGetCount += 1;
      return response(serverDraft);
    });

    modalStub.resetHistory();
    nextModalAction = "cancel";
    await nestedController.replyToPost(secondPost);

    assert.true(
      modalStub.calledOnce,
      "prompts before replacing a saved edit draft even when sequences match"
    );
    assert.strictEqual(
      this.composer.model,
      null,
      "does not open a reply composer when discarding the saved edit draft is canceled"
    );
    assert.strictEqual(
      editDeleteParams.length,
      1,
      "does not delete the saved edit draft when the confirmation is canceled"
    );

    nextModalAction = "stale-confirm";
    await nestedController.replyToPost(secondPost);

    assert.strictEqual(
      editDeleteParams.length,
      1,
      "does not delete the saved edit draft if another composer took ownership during confirmation"
    );
    assert.strictEqual(
      this.composer.model.draftKey,
      "new_topic_during_modal",
      "preserves the composer opened during confirmation"
    );
    this.composer.close();

    nextModalAction = "confirm";
    deleteBehavior = "error";
    await nestedController.replyToPost(secondPost);

    assert.strictEqual(
      editDeleteParams.length,
      2,
      "attempts Draft.clear when discarding the saved edit draft is confirmed"
    );
    assert.strictEqual(
      this.composer.model,
      null,
      "does not open a reply composer when clearing the saved edit draft fails"
    );
    assert.true(
      dialogAlertStub.calledOnce,
      "reports a Draft.clear failure with popupAjaxError"
    );

    deleteBehavior = "out-of-sequence";
    await nestedController.replyToPost(secondPost);

    assert.strictEqual(
      editDeleteParams.length,
      3,
      "sends Draft.clear when confirmed before re-checking server draft state"
    );
    assert.strictEqual(
      this.composer.model,
      null,
      "does not open a reply composer when HTTP 200 Draft.clear left a newer edit draft intact"
    );

    serverDraft = {
      draft: JSON.stringify({
        action: Composer.EDIT,
        postId: firstPost.id,
        reply: "Saved edit draft body",
      }),
      draft_sequence: 0,
    };
    deleteBehavior = "delete";
    await nestedController.replyToPost(secondPost);

    assert.strictEqual(
      editDeleteParams.length,
      4,
      "clears the saved edit draft after confirmation"
    );
    assert.strictEqual(
      editDeleteParams.at(-1).get("sequence"),
      "0",
      "clears the saved edit draft with the server draft_sequence"
    );
    assert.strictEqual(
      this.composer.model.action,
      Composer.REPLY,
      "opens the reply composer after confirming the saved edit draft was deleted"
    );
    assert.strictEqual(
      this.composer.model.draftSequence,
      0,
      "uses the verified draft sequence for the new reply composer"
    );
    assert.strictEqual(
      this.composer.model.reply,
      "",
      "opens an empty reply composer after discarding the saved edit draft"
    );

    this.composer.close();
    nestedController.unsubscribe();
    nestedController.topic = null;
  });

  test("TopicFromParams ignores aborted transitions and clears stale cached draft on refresh failure", async function (assert) {
    this.composer.set(
      "model",
      this.owner.lookup("service:store").createRecord("composer", {
        action: Composer.REPLY,
        composeState: Composer.OPEN,
        draftKey: "topic_108",
        draftSequence: 3,
        reply: "Topic A v1",
      })
    );

    const saveRequests = [];
    pretender.post(
      "/drafts.json",
      (request) => {
        saveRequests.push(request);
        return response({ draft_sequence: 3 + saveRequests.length });
      },
      true
    );

    this.composer.collapse();
    await waitUntil(() => saveRequests.length === 1);
    this.composer.model.set("reply", "Topic A v2");
    this.composer.saveAndCloseComposer();

    const route = this.owner.lookup("route:topic.from-params");
    let topicARefreshes = 0;
    let topicBRefreshes = 0;
    const topicA = {
      id: 108,
      slug: "topic-a",
      postStream: {
        refresh() {
          topicARefreshes += 1;
          return Promise.resolve({});
        },
      },
    };
    const topicB = {
      id: 109,
      slug: "topic-b",
      postStream: {
        refresh() {
          topicBRefreshes += 1;
          return Promise.resolve({});
        },
      },
    };

    let activeTopic = topicA;
    sinon
      .stub(route, "modelFor")
      .withArgs("topic")
      .callsFake(() => activeTopic);

    const transition = { isAborted: false };
    const modelPromise = route.model({ nearPost: 57 }, transition);

    activeTopic = topicB;
    transition.isAborted = true;

    pretender.resolve(saveRequests[0]);
    await waitUntil(() => saveRequests.length === 2);
    pretender.resolve(saveRequests[1]);
    await modelPromise;
    await settled();

    assert.strictEqual(
      topicARefreshes,
      0,
      "does not refresh the abandoned topic"
    );
    assert.strictEqual(
      topicBRefreshes,
      0,
      "does not refresh the newly active topic with stale params"
    );

    const store = this.owner.lookup("service:store");
    const nestedViewCache = this.owner.lookup("service:nested-view-cache");
    const nestedController = this.owner.lookup("controller:nested");
    const cachedTopic = store.createRecord("topic", {
      id: 110,
      slug: "topic-110",
      draft_key: "topic_110",
      draft: JSON.stringify({ reply: "Stale cached draft" }),
      draft_sequence: 2,
    });
    const opPost = store.createRecord("post", {
      id: 1101,
      post_number: 1,
      topic: cachedTopic,
    });
    opPost.topic = cachedTopic;
    nestedController.topic = cachedTopic;
    nestedController.opPost = opPost;
    nestedController.sort = "top";
    nestedController.rootNodes = [];
    nestedController.saveToCache({ postNumber: 1, offsetFromTop: 0 });
    nestedViewCache.useNextTransition();

    pretender.get("/drafts/topic_110.json", () => [500, {}, {}]);

    activeTopic = {
      id: 110,
      slug: "topic-110",
      postStream: {
        refresh() {
          throw new Error("should restore from cache");
        },
      },
    };
    route.siteSettings.nested_replies_enabled = true;

    const restored = await route.model({}, {});
    await settled();

    assert.strictEqual(
      restored._nested.topic.draft,
      null,
      "clears stale cached draft when refreshing freshness fails"
    );

    nestedController.unsubscribe();
    nestedController.topic = null;
    nestedController.rootNodes = [];
  });
});
