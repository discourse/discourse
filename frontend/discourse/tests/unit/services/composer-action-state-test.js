import { getOwner } from "@ember/owner";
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
