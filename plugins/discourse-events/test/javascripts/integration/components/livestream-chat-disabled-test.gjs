import { getOwner } from "@ember/owner";
import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { i18n } from "discourse-i18n";
import LivestreamChatDisabled from "discourse/plugins/discourse-events/discourse/components/livestream/chat-disabled";

const CTA_BUTTON = ".livestream-chat-disabled .empty-state__cta button";
const CLOSE_BUTTON = ".livestream-chat-close .c-navbar__close-drawer-button";

module(
  "Integration | Component | Livestream | chat disabled",
  function (hooks) {
    setupRenderingTest(hooks);

    function stubServices(
      context,
      {
        enableChat = sinon.fake.resolves(),
        isMobileChatVisible = false,
        isMobileModal = false,
        toggleChatVisibility = sinon.fake(),
      } = {}
    ) {
      const owner = getOwner(context);

      owner.unregister("service:chat");
      owner.register("service:chat", { enableChat }, { instantiate: false });

      owner.unregister("service:embeddable-chat");
      owner.register(
        "service:embeddable-chat",
        {
          isMobileChatVisible,
          isMobileModal,
          toggleChatVisibility,
        },
        { instantiate: false }
      );
    }

    test("renders the empty state and enables chat while disabling the CTA in flight", async function (assert) {
      let resolveEnable;
      const enableChat = sinon.fake(
        () =>
          new Promise((resolve) => {
            resolveEnable = resolve;
          })
      );
      stubServices(this, { enableChat });

      await render(<template><LivestreamChatDisabled /></template>);

      assert
        .dom(".livestream-chat-disabled [data-test-title]")
        .hasText(i18n("discourse_events.livestream.chat.disabled_title"));
      assert
        .dom(".livestream-chat-disabled [data-test-body]")
        .hasText(i18n("discourse_events.livestream.chat.disabled_body"));
      assert.dom(CTA_BUTTON).isNotDisabled();

      await click(CTA_BUTTON);

      assert.true(enableChat.calledOnce, "calls chat.enableChat()");
      assert.dom(CTA_BUTTON).isDisabled("disables the CTA while saving");

      resolveEnable();
      await settled();

      assert
        .dom(CTA_BUTTON)
        .isNotDisabled("re-enables the CTA after saving completes");
    });

    test("re-enables the CTA and alerts when enabling chat fails", async function (assert) {
      const enableChat = sinon.fake.rejects({
        jqXHR: { responseJSON: { errors: ["Save failed"] } },
      });
      stubServices(this, { enableChat });

      const alertStub = sinon.stub(
        getOwner(this).lookup("service:dialog"),
        "alert"
      );

      await render(<template><LivestreamChatDisabled /></template>);
      await click(CTA_BUTTON);

      assert.true(enableChat.calledOnce, "attempts to enable chat");
      assert.true(alertStub.calledOnce, "displays the ajax error");
      assert.dom(CTA_BUTTON).isNotDisabled("re-enables the CTA after failure");
    });

    test("hides the close button when rendered inline", async function (assert) {
      stubServices(this);

      await render(
        <template><LivestreamChatDisabled @inline={{true}} /></template>
      );

      assert.dom(".livestream-chat-disabled").hasClass("inline");
      assert.dom(CLOSE_BUTTON).doesNotExist();
    });

    test("invokes @onClose when provided and falls back to toggling visibility", async function (assert) {
      const onClose = sinon.fake();
      const toggleChatVisibility = sinon.fake();
      stubServices(this, { isMobileModal: true, toggleChatVisibility });

      await render(
        <template><LivestreamChatDisabled @onClose={{onClose}} /></template>
      );

      await click(CLOSE_BUTTON);
      assert.true(onClose.calledOnce, "calls @onClose");
      assert.false(toggleChatVisibility.called);

      stubServices(this, { isMobileModal: false, toggleChatVisibility });
      await render(<template><LivestreamChatDisabled /></template>);

      await click(CLOSE_BUTTON);
      assert.true(
        toggleChatVisibility.calledOnce,
        "toggles chat visibility when no @onClose is given"
      );
    });
  }
);
