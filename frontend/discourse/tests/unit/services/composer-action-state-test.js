import { getOwner } from "@ember/owner";
import Service from "@ember/service";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";

function topic(id = 1) {
  return { id, title: `Topic ${id}` };
}

function post(id = 10) {
  return { id, username: `user${id}` };
}

module("Unit | Service | composer-action-state", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.owner.register(
      "service:composer",
      class extends Service {
        model = null;

        destroyDraft() {}
        close() {}
        open() {}
      }
    );
    this.composerActionState = getOwner(this).lookup(
      "service:composer-action-state"
    );
  });

  test("remember stores topic/post when provided", function (assert) {
    const rememberedTopic = topic();
    const rememberedPost = post();

    this.composerActionState.remember({
      topic: rememberedTopic,
      post: rememberedPost,
    });

    assert.deepEqual(this.composerActionState.snapshot, {
      topic: rememberedTopic,
      post: rememberedPost,
    });
  });

  test("null topic does not erase existing snapshot during intentional mode switches", function (assert) {
    const rememberedTopic = topic();
    const rememberedPost = post();

    this.composerActionState.remember({
      topic: rememberedTopic,
      post: rememberedPost,
    });
    this.composerActionState.remember({ topic: null, post: null });

    assert.deepEqual(this.composerActionState.snapshot, {
      topic: rememberedTopic,
      post: rememberedPost,
    });
  });

  test("clear removes stale context", function (assert) {
    this.composerActionState.remember({ topic: topic(), post: post() });
    this.composerActionState.clear();

    assert.deepEqual(this.composerActionState.snapshot, {
      topic: null,
      post: null,
    });
  });

  test("reply as a new group message refreshes suggested addresses after participant edits", async function (assert) {
    const composer = this.owner.lookup("service:composer");
    const composerModel = { reply: "Original reply" };
    composer.set("model", composerModel);
    sinon.stub(composer, "destroyDraft").resolves();
    sinon.stub(composer, "close");
    const open = sinon.stub(composer, "open").resolves();
    const participants = [
      { username: "sender" },
      { username: "overlapping" },
      { username: "direct" },
    ];
    const pm = {
      ...topic(),
      details: {
        allowed_users: participants,
        allowed_groups: [{ name: "team" }],
        reply_direct_usernames: ["sender", "removed"],
      },
    };

    const reload = sinon.stub().callsFake(async () => {
      pm.details.reply_direct_usernames = ["sender", "direct"];
      pm.details.allowed_groups = [{ name: "new_team" }];
    });
    pm.reload = reload;

    await this.composerActionState.selectAction("reply_as_new_group_message", {
      options: {},
      composerModel,
      topic: pm,
    });

    assert.true(
      reload.calledOnce,
      "fetches current recipients before composing"
    );
    assert.strictEqual(
      open.firstCall.args[0].recipients,
      "sender,direct,new_team"
    );
    assert.deepEqual(
      pm.details.allowed_users.map((user) => user.username),
      ["sender", "overlapping", "direct"]
    );
  });

  test("reply as a new group message preserves text typed during recipient refresh", async function (assert) {
    const composer = this.owner.lookup("service:composer");
    const composerModel = { reply: "Original reply" };
    composer.set("model", composerModel);
    sinon.stub(composer, "destroyDraft").resolves();
    sinon.stub(composer, "close");
    const open = sinon.stub(composer, "open").resolves();
    let finishReload;
    const pm = {
      ...topic(),
      details: { reply_direct_usernames: ["recipient"], allowed_groups: [] },
      reload: () => new Promise((resolve) => (finishReload = resolve)),
    };

    const selection = this.composerActionState.selectAction(
      "reply_as_new_group_message",
      { options: { reply: composerModel.reply }, composerModel, topic: pm }
    );
    composerModel.reply = "Original reply with more text";
    finishReload();
    await selection;

    assert.strictEqual(
      open.firstCall.args[0].reply,
      "Original reply with more text",
      "the new message contains the latest reply"
    );
  });

  test("reply as a new group message leaves a different active composer untouched", async function (assert) {
    const composer = this.owner.lookup("service:composer");
    const composerModel = { reply: "Original reply" };
    composer.set("model", composerModel);
    const destroyDraft = sinon.stub(composer, "destroyDraft").resolves();
    const close = sinon.stub(composer, "close");
    const open = sinon.stub(composer, "open").resolves();
    let finishReload;
    const pm = {
      ...topic(),
      details: { reply_direct_usernames: ["recipient"], allowed_groups: [] },
      reload: () => new Promise((resolve) => (finishReload = resolve)),
    };

    const selection = this.composerActionState.selectAction(
      "reply_as_new_group_message",
      { options: { reply: composerModel.reply }, composerModel, topic: pm }
    );
    const activeComposer = { reply: "Another draft" };
    composer.set("model", activeComposer);
    finishReload();
    await selection;

    assert.false(destroyDraft.called, "does not delete the active draft");
    assert.false(close.called, "does not close the active composer");
    assert.false(open.called, "does not replace the active composer");
    assert.strictEqual(
      composer.model,
      activeComposer,
      "keeps the active model"
    );
    assert.strictEqual(activeComposer.reply, "Another draft", "keeps its text");
  });

  test("selectAction returns false for plugin/custom actions", async function (assert) {
    assert.false(
      await this.composerActionState.selectAction("plugin_action", {
        options: {},
        composerModel: {},
        topic: null,
        post: null,
      })
    );
  });
});
