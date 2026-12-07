import { waitUntil } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import AiBotKeyboardScroll from "discourse/plugins/discourse-ai/discourse/lib/ai-bot-keyboard-scroll";

module("Unit | Lib | ai-bot-keyboard-scroll", function (hooks) {
  hooks.afterEach(function () {
    this.keyboardScroll?.close(false);
    sinon.restore();
  });

  test("dismissal keeps the cloaked post reached by scrolling at its reading position", async function (assert) {
    const stream = document.createElement("div");
    document.getElementById("qunit-fixture").append(stream);
    stream.innerHTML = `
      <div data-post-number="1"><article id="post_1"></article></div>
      <div data-post-number="21" class="post-stream--cloaked" id="post_21"></div>
    `;
    const first = stream.firstElementChild;
    const cloaked = stream.lastElementChild;
    const hitTest = sinon.stub(document, "elementFromPoint").returns(first);
    const position = sinon.stub(cloaked, "getBoundingClientRect");
    const scrollBy = sinon.stub(window, "scrollBy");
    this.keyboardScroll = new AiBotKeyboardScroll(
      document.createElement("div"),
      () => {}
    );

    this.keyboardScroll.open(stream);
    hitTest.returns(cloaked);
    position.returns(new DOMRect(0, 100, 300, 150));
    stream.dispatchEvent(new Event("scroll"));

    position.returns(new DOMRect(0, 3000, 300, 150));
    this.keyboardScroll.close(true);

    assert.deepEqual(
      scrollBy.firstCall.args,
      [0, 2900],
      "the window restores the post before the first paint"
    );

    position.returns(new DOMRect(0, 112, 300, 150));
    await waitUntil(() => scrollBy.calledTwice);
    assert.deepEqual(
      scrollBy.secondCall.args,
      [0, 12],
      "the window also corrects the final keyboard dismissal shift"
    );
  });
});
