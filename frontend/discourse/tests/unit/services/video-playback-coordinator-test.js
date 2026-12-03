import { getOwner } from "@ember/owner";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";

class Player {
  started = 0;

  startFromLink() {
    this.started++;
  }
}

module("Unit | Service | video-playback-coordinator", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.coordinator = getOwner(this).lookup(
      "service:video-playback-coordinator"
    );
    this.link = { topicId: 7, postNumber: 3, video: 2, seconds: 83 };
    this.place = { topicId: 7, postNumber: 3, video: 2 };
  });

  test("starts the video a link asks for when its player is already shown", function (assert) {
    const linked = new Player();
    const other = new Player();
    this.coordinator.registerInPost(linked, this.place);
    this.coordinator.registerInPost(other, { ...this.place, video: 1 });

    this.coordinator.followLink(this.link);

    assert.strictEqual(linked.started, 1, "the linked video is started");
    assert.strictEqual(other.started, 0, "the post's other video is not");
    assert.strictEqual(this.coordinator.takeLinkedStart(linked), 83);
    assert.strictEqual(this.coordinator.takeLinkedStart(other), null);
  });

  test("starts the video a link asks for once its player is shown", function (assert) {
    const player = new Player();
    this.coordinator.followLink(this.link);

    this.coordinator.registerInPost(player, this.place);

    assert.strictEqual(player.started, 1);
  });

  test("follows a link once", function (assert) {
    const player = new Player();
    const next = new Player();
    this.coordinator.followLink(this.link);
    this.coordinator.registerInPost(player, this.place);
    this.coordinator.takeLinkedStart(player);
    this.coordinator.unregister(player);

    this.coordinator.registerInPost(next, this.place);

    assert.strictEqual(next.started, 0, "the next player is not started");
    assert.strictEqual(this.coordinator.takeLinkedStart(next), null);
  });

  test("forgets a link when another one without a time is followed", function (assert) {
    const player = new Player();
    this.coordinator.followLink(this.link);
    this.coordinator.followLink(null);

    this.coordinator.registerInPost(player, this.place);

    assert.strictEqual(player.started, 0);
  });
});
