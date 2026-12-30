import { getOwner } from "@ember/owner";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import ModalContainer from "discourse/components/modal-container";
import { forceMobile, resetMobile } from "discourse/lib/mobile";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import ChatNavbarChannelMenu from "discourse/plugins/chat/discourse/components/chat/navbar/channel-menu";
import {
  registerChatChannelNavbarAction,
  resetChatChannelNavbarActions,
} from "discourse/plugins/chat/discourse/lib/chat-channel-navbar-actions";
import ChatFabricators from "discourse/plugins/chat/discourse/lib/fabricators";

module("Component | ChatNavbar | ChannelMenu", function (hooks) {
  setupRenderingTest(hooks, { stubRouter: true });

  hooks.beforeEach(function () {
    this.fabricators = new ChatFabricators(getOwner(this));
    this.chatStateManager = getOwner(this).lookup("service:chat-state-manager");
    this.channel = this.fabricators.channel();
    this.channel.pinnedMessagesCount = 1;

    resetChatChannelNavbarActions();
    registerChatChannelNavbarAction({
      id: "foo",
      icon: "star",
      label: "chat.search.short_title",
      displayed: () => this.showFoo,
      action: () => (this.triggered = true),
    });
    this.showFoo = true;
  });

  hooks.afterEach(function () {
    resetMobile();
    resetChatChannelNavbarActions();
  });

  test("renders the actions as buttons on desktop", async function (assert) {
    await render(
      <template><ChatNavbarChannelMenu @channel={{this.channel}} /></template>
    );

    assert.dom(".c-navbar__channel-menu-trigger").doesNotExist();
    assert.dom(".c-navbar__pins-btn").doesNotExist();
    await click(".c-navbar__foo-btn");

    assert.true(this.triggered, "the action is called");
  });

  test("groups several actions in a menu on mobile", async function (assert) {
    forceMobile();

    await render(
      <template>
        <ChatNavbarChannelMenu @channel={{this.channel}} />
        <ModalContainer />
      </template>
    );
    await click(".c-navbar__channel-menu-trigger");

    assert.dom(".c-navbar__channel-menu .c-navbar__pins-btn").exists();
    assert.dom(".c-navbar__channel-menu .c-navbar__foo-btn").exists();
  });

  test("renders a lone action as a button on mobile", async function (assert) {
    forceMobile();
    this.showFoo = false;

    await render(
      <template><ChatNavbarChannelMenu @channel={{this.channel}} /></template>
    );

    assert.dom(".c-navbar__channel-menu-trigger").doesNotExist();
    assert.dom(".c-navbar__pins-btn").exists();
  });

  test("does not show actions when the drawer is collapsed", async function (assert) {
    this.chatStateManager.didCollapseDrawer();

    await render(
      <template><ChatNavbarChannelMenu @channel={{this.channel}} /></template>
    );

    assert.dom(".c-navbar__foo-btn").doesNotExist();
  });
});
