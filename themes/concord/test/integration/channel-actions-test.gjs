import { render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import ChannelActions from "../../discourse/lib/channel-actions.js";

module("Integration | Concord | ChannelActions", function (hooks) {
  setupRenderingTest(hooks);

  const name = "<b>Arts & crafts</b>";

  test("the delete dialog shows a voice room name as text", async function (assert) {
    await render(<template><DialogHolder /></template>);

    const actions = new ChannelActions(this.owner, {}, { forLink: () => null });
    const items = actions.channelItems({
      channelKey: "voice:1",
      room: { name, can_manage: true },
    });
    items.find((item) => item.danger).action();
    await settled();

    assert
      .dom(".dialog-body")
      .includesText(name, "the room name is literal text");
  });

  test("the delete dialog shows a sidebar section name as text", async function (assert) {
    await render(<template><DialogHolder /></template>);

    const actions = new ChannelActions(this.owner, { sections: [{ name }] });
    actions
      .sectionItems(0)
      .find((item) => item.danger)
      .action();
    await settled();

    assert
      .dom(".dialog-body")
      .includesText(name, "the section name is literal text");
  });
});
