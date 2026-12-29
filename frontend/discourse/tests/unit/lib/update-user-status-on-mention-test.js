import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import {
  destroyUserStatusOnMentions,
  updateUserStatusOnMention,
} from "discourse/lib/update-user-status-on-mention";

const STATUS_A = { emoji: "coffee", description: "Getting coffee" };
const STATUS_B = { emoji: "palm_tree", description: "On vacation" };

function createMention(username = "alice") {
  const mention = document.createElement("a");
  mention.className = "mention";
  mention.setAttribute("href", `/u/${username}`);
  mention.textContent = `@${username}`;
  return mention;
}

module("Unit | Lib | update-user-status-on-mention", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.instances = [];
    const tooltip = this.owner.lookup("service:tooltip");
    const originalRegister = tooltip.register;
    sinon.stub(tooltip, "register").get(() => (...args) => {
      const instance = originalRegister(...args);
      const originalDestroy = instance.destroy;
      const destroySpy = sinon.spy((...destroyArgs) =>
        originalDestroy(...destroyArgs)
      );
      sinon.stub(instance, "destroy").get(() => destroySpy);
      this.instances.push({ instance, destroySpy });
      return instance;
    });
  });

  hooks.afterEach(function () {
    destroyUserStatusOnMentions();
    sinon.restore();
  });

  test("updating or clearing a mention status destroys the previous tooltip instance", function (assert) {
    const mention = createMention("alice");

    updateUserStatusOnMention(this.owner, mention, STATUS_A);
    updateUserStatusOnMention(this.owner, mention, STATUS_B);
    assert.true(
      this.instances[0].destroySpy.calledOnce,
      "destroys the previous tooltip instance when updating"
    );

    updateUserStatusOnMention(this.owner, mention, null);
    assert.true(
      this.instances[1].destroySpy.calledOnce,
      "destroys the tooltip instance when clearing status"
    );
    assert.strictEqual(
      mention.querySelector("span.user-status-message"),
      null,
      "removes the status element when clearing status"
    );
  });

  test("destroyUserStatusOnMentions scopes cleanup to a container and tears down remaining mentions with no arguments", function (assert) {
    const containerA = document.createElement("div");
    const containerB = document.createElement("div");
    const mentionA = createMention("alice");
    const mentionB = createMention("bob");
    containerA.appendChild(mentionA);
    containerB.appendChild(mentionB);

    updateUserStatusOnMention(this.owner, mentionA, STATUS_A);
    updateUserStatusOnMention(this.owner, mentionB, STATUS_B);

    destroyUserStatusOnMentions(containerA);
    assert.true(
      this.instances[0].destroySpy.calledOnce,
      "destroys tooltip instance for mention inside the target container"
    );
    assert.false(
      this.instances[1].destroySpy.called,
      "leaves tooltip instance for mention outside the target container intact"
    );

    destroyUserStatusOnMentions();
    assert.true(
      this.instances[1].destroySpy.calledOnce,
      "destroys remaining tracked tooltip instance with no container argument"
    );
    assert.strictEqual(
      this.instances[0].destroySpy.callCount,
      1,
      "does not re-destroy already cleared instance"
    );
  });
});
