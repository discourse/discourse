import { settled, waitUntil } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import { USER_OPTION_COMPOSITION_MODES } from "discourse/lib/constants";
import Composer from "discourse/models/composer";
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

    const secondParams = new URLSearchParams(requests[1].requestBody);
    const secondData = JSON.parse(secondParams.get("data"));

    assert.strictEqual(requests.length, 2, "sends one final draft save");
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

  test("saveAndCloseComposer omits the success toast when the queued save fails", async function (assert) {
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
    const requests = [];

    pretender.post(
      "/drafts.json",
      (request) => {
        requests.push(request);
        if (requests.length === 1) {
          return response({ draft_sequence: 1 });
        }
        return response(409, { errors: ["conflict"] });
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

    assert.strictEqual(
      toasts.activeToasts.length,
      0,
      "does not show a draft saved toast when the final save rejects"
    );
  });
});
