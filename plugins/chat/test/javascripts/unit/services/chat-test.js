import { settled } from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import { withPluginApi } from "discourse/lib/plugin-api";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Unit | Service | chat", function (needs) {
  needs.user();

  needs.hooks.beforeEach(function () {
    Object.defineProperty(this, "currentUser", {
      get: () => this.container.lookup("service:current-user"),
    });
    Object.defineProperty(this, "chat", {
      get: () => this.container.lookup("service:chat"),
    });
    this.chatTrackingStateManager = this.container.lookup(
      "service:chat-tracking-state-manager"
    );
    this.chatPanePendingManager = this.container.lookup(
      "service:chat-pane-pending-manager"
    );
    sinon
      .stub(this.chatTrackingStateManager, "allChannelUrgentCount")
      .returns(5);
    sinon
      .stub(this.chatPanePendingManager, "totalPendingMessageCount")
      .get(() => 10);
  });

  test("getDocumentTitleCount returns urgent count when title_count_mode is 'notifications'", function (assert) {
    this.currentUser.user_option.title_count_mode = "notifications";

    const count = this.chat.getDocumentTitleCount();

    assert.strictEqual(
      count,
      5,
      "returns only urgent count (mentions, DMs, watched threads)"
    );
  });

  test("getDocumentTitleCount returns pending count when title_count_mode is 'contextual'", function (assert) {
    this.currentUser.user_option.title_count_mode = "contextual";

    const count = this.chat.getDocumentTitleCount();

    assert.strictEqual(count, 10, "returns pending count");
  });

  test("getDocumentTitleCount returns pending count when user_option is null", function (assert) {
    this.currentUser.user_option = null;

    const count = this.chat.getDocumentTitleCount();

    assert.strictEqual(count, 10, "returns pending count");
  });

  test("updatePresence leaves chat presence while chat isn't open", async function (assert) {
    const { enter, leave } = (this.chat.presenceChannel = {
      enter: sinon.stub(),
      leave: sinon.stub(),
    });

    this.chat.updatePresence();
    await settled();

    assert.false(enter.called, "doesn't enter");
    assert.true(leave.calledOnce, "leaves");
  });

  test("updatePresence counts what chat-presence-active says is active", async function (assert) {
    withPluginApi((api) => {
      api.registerValueTransformer("chat-presence-active", () => true);
    });
    const { enter, leave } = (this.chat.presenceChannel = {
      enter: sinon.stub(),
      leave: sinon.stub(),
    });

    this.chat.updatePresence();
    await settled();

    assert.true(enter.calledOnce, "enters");
    assert.false(leave.called, "doesn't leave");
  });

  test("updatePresence still respects hidden presence", async function (assert) {
    withPluginApi((api) => {
      api.registerValueTransformer("chat-presence-active", () => true);
    });
    this.currentUser.user_option.hide_presence = true;
    const { enter } = (this.chat.presenceChannel = {
      enter: sinon.stub(),
      leave: sinon.stub(),
    });

    this.chat.updatePresence();
    await settled();

    assert.false(enter.called, "doesn't enter");
  });

  test("enableChat saves preference, updates user state, and activates chat", async function (assert) {
    this.currentUser.set("can_chat", true);
    this.currentUser.set("has_chat_enabled", false);
    this.currentUser.set("user_option.chat_enabled", false);

    const saveStub = sinon.stub(this.currentUser, "save").resolves();
    const loadChannelsStub = sinon.stub(this.chat, "loadChannels").resolves();
    const appEvents = this.container.lookup("service:app-events");
    let enabledTriggered = false;
    const onEnabled = () => {
      enabledTriggered = true;
    };
    appEvents.on("chat:enabled", onEnabled);

    try {
      await this.chat.enableChat();

      assert.true(
        saveStub.calledOnceWithExactly(["chat_enabled"]),
        "saves the chat_enabled user option"
      );
      assert.true(
        this.currentUser.user_option.chat_enabled,
        "enables the user option"
      );
      assert.true(
        this.currentUser.has_chat_enabled,
        "updates currentUser.has_chat_enabled"
      );
      assert.true(this.chat.userCanChat, "userCanChat becomes true");
      assert.false(
        this.chat.chatDisabledInPreferences,
        "chatDisabledInPreferences becomes false"
      );
      assert.true(enabledTriggered, "triggers chat:enabled app event");
      assert.true(
        loadChannelsStub.calledWith({ silent: true }),
        "loads chat channels and leaves error reporting to the caller"
      );
    } finally {
      appEvents.off("chat:enabled", onEnabled);
    }
  });

  test("enableChat reverts preference when saving fails", async function (assert) {
    this.currentUser.set("can_chat", true);
    this.currentUser.set("has_chat_enabled", false);
    this.currentUser.set("user_option.chat_enabled", false);

    sinon.stub(this.currentUser, "save").rejects(new Error("save failed"));
    const loadChannelsStub = sinon.stub(this.chat, "loadChannels").resolves();

    await assert.rejects(
      this.chat.enableChat(),
      /save failed/,
      "rethrows the save error"
    );
    assert.false(
      this.currentUser.user_option.chat_enabled,
      "reverts user_option.chat_enabled"
    );
    assert.false(
      this.currentUser.has_chat_enabled,
      "does not mark chat as enabled"
    );
    assert.false(loadChannelsStub.called, "does not load channels on failure");
  });

  test("enableChat shares one save between concurrent calls", async function (assert) {
    this.currentUser.set("can_chat", true);
    this.currentUser.set("has_chat_enabled", false);
    this.currentUser.set("user_option.chat_enabled", false);

    let resolveSave;
    const saveStub = sinon.stub(this.currentUser, "save").returns(
      new Promise((resolve) => {
        resolveSave = resolve;
      })
    );
    sinon.stub(this.chat, "loadChannels").resolves();

    const first = this.chat.enableChat();
    const second = this.chat.enableChat();

    assert.strictEqual(first, second, "returns the in-flight promise");

    resolveSave();
    await Promise.all([first, second]);

    assert.true(saveStub.calledOnce, "saves the preference once");
  });

  test("enableChat rejects when loading channels fails", async function (assert) {
    this.currentUser.set("can_chat", true);
    this.currentUser.set("has_chat_enabled", false);
    this.currentUser.set("user_option.chat_enabled", false);

    sinon.stub(this.currentUser, "save").resolves();
    sinon.stub(this.chat, "loadChannels").rejects(new Error("load failed"));

    await assert.rejects(this.chat.enableChat(), /load failed/);
  });

  test("enableChat is a no-op when chat is disabled for the site", async function (assert) {
    this.siteSettings.chat_enabled = false;
    this.currentUser.set("can_chat", true);
    this.currentUser.set("has_chat_enabled", false);

    const saveStub = sinon.stub(this.currentUser, "save").resolves();

    await this.chat.enableChat();

    assert.false(saveStub.called, "does not save preference");
  });

  test("enableChat is a no-op when user cannot chat", async function (assert) {
    this.currentUser.set("can_chat", false);
    this.currentUser.set("has_chat_enabled", false);

    const saveStub = sinon.stub(this.currentUser, "save").resolves();

    await this.chat.enableChat();

    assert.false(saveStub.called, "does not save preference");
  });
});
