import Component from "@glimmer/component";
import EmberObject, { computed } from "@ember/object";
import { render, settled } from "@ember/test-helpers";
import { setupRenderingTest } from "ember-qunit";
import { module, test } from "qunit";
import BufferedProxy from "discourse/lib/buffered-proxy";

class Host extends EmberObject {
  @computed("buffered.name")
  get upper() {
    return this.buffered.name.toUpperCase();
  }
}

module("Integration | Lib | buffered-proxy", function (hooks) {
  setupRenderingTest(hooks);

  test("native access is buffered and autotracked", async function (assert) {
    const model = EmberObject.create({ name: "original" });
    const buffered = BufferedProxy.create({ content: model });

    class Probe extends Component {
      get name() {
        return buffered.name;
      }

      <template>
        <span class="probe">{{this.name}}</span>
      </template>
    }

    await render(<template><Probe /></template>);
    assert.dom(".probe").hasText("original");

    buffered.name = "buffered";
    await settled();
    assert.dom(".probe").hasText("buffered", "tracks buffered writes");
    assert.strictEqual(model.name, "original", "leaves content untouched");
    assert.true(buffered.hasChanges);

    buffered.discardChanges();
    await settled();
    assert.dom(".probe").hasText("original", "tracks discards");

    model.set("name", "content");
    await settled();
    assert.dom(".probe").hasText("content", "tracks content writes");

    buffered.name = "applied";
    buffered.applyChanges();
    assert.strictEqual(model.name, "applied", "applies native writes");
  });

  test("keeps classic dependent keys and destruction working", async function (assert) {
    const model = EmberObject.create({ name: "original" });
    const buffered = BufferedProxy.create({ content: model });
    const host = Host.create({ buffered });

    assert.strictEqual(host.upper, "ORIGINAL");

    buffered.set("name", "buffered");
    assert.strictEqual(host.upper, "BUFFERED", "invalidates on buffer writes");

    buffered.discardChanges();
    model.set("name", "content");
    assert.strictEqual(host.upper, "CONTENT", "invalidates on content writes");

    buffered.destroy();
    await settled();
    assert.strictEqual(buffered.get("content"), null, "runs willDestroy");
  });
});
