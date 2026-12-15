import { getOwner } from "@ember/owner";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DMenus from "discourse/float-kit/components/d-menus";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";
import ChatChannelSidebarContextMenu from "discourse/plugins/chat/discourse/components/chat-channel-sidebar-context-menu";
import ChatFabricators from "discourse/plugins/chat/discourse/lib/fabricators";

const LEVEL = ".chat-channel-sidebar-link-menu__notification-level";

module(
  "Integration | Component | ChatChannelSidebarContextMenu - new select controls",
  function (hooks) {
    setupRenderingTest(hooks, { stubRouter: true });

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
      const channel = new ChatFabricators(getOwner(this)).channel({ id: 7 });
      channel.currentUserMembership.notificationLevel = "mention";
      this.channel = channel;
      this.data = { channel };
      this.close = sinon.spy();
    });

    test("saves a picked notification level and closes the menu", async function (assert) {
      let body;
      pretender.put(
        "/chat/api/channels/7/notifications-settings/me",
        (request) => {
          body = request.requestBody;
          return response({ membership: { notification_level: "always" } });
        }
      );

      await render(
        <template>
          <ChatChannelSidebarContextMenu
            @close={{this.close}}
            @data={{this.data}}
          />
          <DMenus />
        </template>
      );

      assert.dSelect(LEVEL).hasValue("mention");
      assert
        .dom(`${LEVEL} .d-select__caption`)
        .hasText(i18n("chat.channel_settings.notification_settings_context"));

      await dSelect(LEVEL).select("always");

      assert.true(
        decodeURIComponent(body).includes("notification_level]=always")
      );
      assert.dSelect(LEVEL).hasValue("always");
      assert.true(this.close.calledOnce);
    });

    test("keeps the held level when saving fails", async function (assert) {
      pretender.put("/chat/api/channels/7/notifications-settings/me", () =>
        response(422, { errors: ["No"] })
      );

      await render(
        <template>
          <ChatChannelSidebarContextMenu
            @close={{this.close}}
            @data={{this.data}}
          />
          <DMenus />
        </template>
      );
      await dSelect(LEVEL).select("never");

      assert.dSelect(LEVEL).hasValue("mention");
      assert.true(this.close.calledOnce);
    });

    test("shows one submenu at a time, and stays open itself", async function (assert) {
      const mute = ".chat-channel-sidebar-link-menu__open-mute-settings";
      const muteSubmenu = ".chat-channel-sidebar-link-menu__mute-channel";

      await render(
        <template>
          <ChatChannelSidebarContextMenu
            @close={{this.close}}
            @data={{this.data}}
          />
          <DMenus />
        </template>
      );

      await click(mute);
      assert.dom(muteSubmenu).exists();

      await dSelect(LEVEL).open();
      assert.dom(muteSubmenu).doesNotExist("replaced by the levels");
      assert.dom("[role='option']").exists({ count: 3 });

      await click(mute);
      assert.dom("[role='option']").doesNotExist("replaced by the durations");
      assert.dom(muteSubmenu).exists();

      assert.true(this.close.notCalled, "the channel menu stays open");
    });
  }
);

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
