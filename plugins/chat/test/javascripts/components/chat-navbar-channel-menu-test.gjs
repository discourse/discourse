import { getOwner } from "@ember/owner";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import ChatNavbarChannelMenu from "discourse/plugins/chat/discourse/components/chat/navbar/channel-menu";
import ChatFabricators from "discourse/plugins/chat/discourse/lib/fabricators";

module("Component | ChatNavbar | ChannelMenu", function (hooks) {
  setupRenderingTest(hooks, { stubRouter: true });

  hooks.beforeEach(function () {
    this.fabricators = new ChatFabricators(getOwner(this));
    this.chatStateManager = getOwner(this).lookup("service:chat-state-manager");
    this.channel = this.fabricators.channel();
  });

  test("renders a lone action as a button", async function (assert) {
    this.toggled = false;
    const onToggleFilter = () => (this.toggled = true);

    await render(
      <template>
        <ChatNavbarChannelMenu
          @canSearchChat={{true}}
          @channel={{this.channel}}
          @onToggleFilter={{onToggleFilter}}
        />
      </template>
    );
    assert.dom(".c-navbar__channel-menu-trigger").doesNotExist();
    await click(".c-navbar__search-btn");

    assert.true(this.toggled, "the filter callback is called");
  });

  test("renders nothing without actions", async function (assert) {
    await render(
      <template>
        <ChatNavbarChannelMenu
          @canSearchChat={{false}}
          @channel={{this.channel}}
        />
      </template>
    );
    assert.dom(".c-navbar__search-btn").doesNotExist();
    assert.dom(".c-navbar__channel-menu-trigger").doesNotExist();
  });

  test("groups several actions in a menu", async function (assert) {
    this.channel.pinnedMessagesCount = 1;
    this.channel.pinsDismissedAboveId = 1;

    await render(
      <template>
        <ChatNavbarChannelMenu
          @canSearchChat={{true}}
          @channel={{this.channel}}
        />
      </template>
    );
    await click(".c-navbar__channel-menu-trigger");

    assert.dom(".c-navbar__channel-menu .c-navbar__search-btn").exists();
    assert.dom(".c-navbar__channel-menu .c-navbar__pins-btn").exists();
  });

  test("does not show actions when the drawer is collapsed", async function (assert) {
    this.chatStateManager.didCollapseDrawer();

    await render(
      <template>
        <ChatNavbarChannelMenu
          @canSearchChat={{true}}
          @channel={{this.channel}}
        />
      </template>
    );

    assert.dom(".c-navbar__search-btn").doesNotExist();
  });
});
