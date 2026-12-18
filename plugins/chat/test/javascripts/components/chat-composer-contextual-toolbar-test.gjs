import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { click, render, settled, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { USER_OPTION_COMPOSITION_MODES } from "discourse/lib/constants";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import ChatComposerChannel from "discourse/plugins/chat/discourse/components/chat/composer/channel";
import ChatComposerPendingThread from "discourse/plugins/chat/discourse/components/chat/composer/pending-thread";
import ChatFabricators from "discourse/plugins/chat/discourse/lib/fabricators";
import ChatMessage from "discourse/plugins/chat/discourse/models/chat-message";

module("Component | ChatComposer | ContextualToolbar", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.enable_composer_picker_and_rich_chat = true;
    this.currentUser.set(
      "user_option.composition_mode",
      USER_OPTION_COMPOSITION_MODES.rich
    );
    this.channel = new ChatFabricators(this.owner).channel();
    this.draft = ChatMessage.createDraftMessage(this.channel, {
      user: this.currentUser,
      message: "[example](https://example.com) after",
    });
    this.pane = { sending: false };
    this.site.hashtag_configurations = { "chat-composer": [] };
  });

  test("keeps the formatting bar in place while the editor loads", async function (assert) {
    this.owner.lookup("service:chat-formatting-bar").shown = true;
    let initialHeight;
    const measure = (element) =>
      element.querySelector(".chat-composer__inner-container").offsetHeight;
    const onInsert = (element) => {
      initialHeight = measure(element);
      assert
        .dom(".chat-composer__input.ProseMirror")
        .doesNotExist("the rich editor is still loading");
      assert
        .dom(".chat-composer__formatting-bar")
        .hasAttribute("inert", "", "the toolbar cannot be used yet");
    };

    await render(
      <template>
        <div {{didInsert onInsert}}>
          <ChatComposerChannel @channel={{this.channel}} />
        </div>
      </template>
    );

    await waitFor(".chat-composer__input.ProseMirror");
    assert.strictEqual(
      measure(this.element),
      initialHeight,
      "loading the editor preserves the composer height"
    );
    assert
      .dom(".chat-composer__formatting-bar")
      .doesNotHaveAttribute(
        "inert",
        "the toolbar is available once the editor loads"
      );
  });

  test("temporarily replaces the formatting bar with link controls on narrow screens", async function (assert) {
    sinon
      .stub(this.owner.lookup("service:capabilities"), "viewport")
      .value({ sm: false });
    this.owner.lookup("service:chat-formatting-bar").shown = true;
    await render(
      <template>
        <ChatComposerPendingThread
          @channel={{this.channel}}
          @draft={{this.draft}}
          @pane={{this.pane}}
        />
      </template>
    );
    await waitFor(".chat-composer__input.ProseMirror");
    const { view } = this.owner.lookup("service:chat-thread-composer").editor;
    view.dispatch(
      view.state.tr.setSelection(
        view.state.selection.constructor.create(view.state.doc, 3)
      )
    );
    await settled();

    assert
      .dom(".chat-composer__contextual-toolbar .composer-link-toolbar__edit")
      .exists("link editing is available on narrow screens");
    assert
      .dom(".chat-composer__formatting-bar")
      .doesNotExist("contextual controls take precedence");
    await click(
      ".chat-composer__contextual-toolbar .composer-link-toolbar__unlink"
    );

    assert
      .dom(".chat-composer__input a")
      .doesNotExist("unlink removes the mark");
    assert
      .dom(".chat-composer__contextual-toolbar")
      .doesNotExist("the contextual controls close when the link is removed");
    assert
      .dom(".chat-composer__formatting-bar")
      .exists("the preferred formatting bar is restored");
    assert.strictEqual(
      this.draft.message,
      "example after",
      "the draft retains the link text"
    );
  });
});
