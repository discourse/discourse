import { getOwner } from "@ember/owner";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DMenus from "discourse/float-kit/components/d-menus";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import ChatChannelSidebarContextMenu from "discourse/plugins/chat/discourse/components/chat-channel-sidebar-context-menu";
import ChatFabricators from "discourse/plugins/chat/discourse/lib/fabricators";

module(
  "Integration | Component | ChatChannelSidebarContextMenu",
  function (hooks) {
    setupRenderingTest(hooks, { stubRouter: true });

    hooks.beforeEach(function () {
      const channel = new ChatFabricators(getOwner(this)).channel({ id: 7 });
      this.data = { channel };
      this.close = sinon.spy();
    });

    test("shows one submenu at a time, and stays open itself", async function (assert) {
      const openMute = ".chat-channel-sidebar-link-menu__open-mute-settings";
      const openNotifications =
        ".chat-channel-sidebar-link-menu__open-notification-settings";
      const muteSubmenu = ".chat-channel-sidebar-link-menu__mute-channel";
      const notificationSubmenu =
        ".chat-channel-sidebar-link-menu__notification-level-always";

      await render(
        <template>
          <ChatChannelSidebarContextMenu
            @close={{this.close}}
            @data={{this.data}}
          />
          <DMenus />
        </template>
      );

      await click(openMute);
      assert.dom(muteSubmenu).exists();

      await click(openNotifications);
      assert.dom(notificationSubmenu).exists();
      assert.dom(muteSubmenu).doesNotExist("replaced by the levels");

      await click(openMute);
      assert.dom(muteSubmenu).exists();
      assert.dom(notificationSubmenu).doesNotExist("replaced by the durations");

      assert.true(this.close.notCalled, "the channel menu stays open");
    });
  }
);
