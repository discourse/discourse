import { tracked } from "@glimmer/tracking";
import Service from "@ember/service";
import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import ModalContainer from "discourse/components/modal-container";
import DMenu from "discourse/float-kit/components/d-menu";
import DMenus from "discourse/float-kit/components/d-menus";
import { formatShortcut } from "discourse/lib/shortcut-format";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { logIn } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";
import LiveParticipantSidebarContextMenu from "discourse/plugins/live/discourse/components/live-participant-sidebar-context-menu";
import LiveVoiceSettingsModal from "discourse/plugins/live/discourse/components/modal/live-voice-settings";

class LiveWebrtcStub extends Service {
  @tracked audioEnabled = true;
  @tracked pttEnabled = false;

  pttKey = "Space";

  allowedVoiceQualityTiers() {
    return [];
  }

  canSendFile() {
    return true;
  }

  getParticipantVolume() {
    return 1;
  }

  isParticipantMuted() {
    return false;
  }
}

module(
  "Integration | Component | LiveParticipantSidebarContextMenu",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      logIn(this.owner);
      this.owner.unregister("service:live-webrtc");
      this.owner.register("service:live-webrtc", LiveWebrtcStub);

      this.selectedParticipantId = null;
      this.closed = false;
      this.menuData = {
        room: { id: 1, room_type: "open" },
        participant: { id: 2, username: "bob" },
        isCurrentUser: false,
        onSpotlight: (participantId) => {
          this.selectedParticipantId = participantId;
        },
      };
      this.closeMenu = () => {
        this.closed = true;
      };
    });

    test("keeps focus in voice settings opened from the participant menu button", async function (assert) {
      sinon.stub(LiveVoiceSettingsModal.prototype, "startPreview");
      this.menuData.isCurrentUser = true;

      await render(
        <template>
          <DMenu @icon="ellipsis-vertical" @identifier="participant-menu">
            <:content as |menu|>
              <LiveParticipantSidebarContextMenu
                @close={{menu.close}}
                @data={{this.menuData}}
              />
            </:content>
          </DMenu>
          <DMenus />
          <ModalContainer />
        </template>
      );

      await click(".participant-menu-trigger");
      await click(".live-participant-sidebar-context-menu__voice-settings-btn");

      assert.dom(".live-voice-settings-modal :focus").exists();
      await click(".live-voice-settings-modal .modal-close");
      assert.dom(".participant-menu-trigger").isFocused();
    });

    test("offers file transfer through the shared participant menu", async function (assert) {
      this.owner.lookup("service:current-user").live_can_send_files = true;
      const modal = this.owner.lookup("service:modal");
      let model;
      modal.show = (_component, options) => {
        model = options.model;
      };
      await render(
        <template>
          <LiveParticipantSidebarContextMenu
            @close={{this.closeMenu}}
            @data={{this.menuData}}
          />
        </template>
      );
      await click(".live-participant-sidebar-context-menu__send-file-btn");
      assert.true(this.closed);
      assert.strictEqual(model.room.id, 1);
      assert.strictEqual(model.participant.id, 2);
    });

    test("hides file action when disabled or unavailable", async function (assert) {
      this.owner.lookup("service:current-user").live_can_send_files = false;
      await render(
        <template>
          <LiveParticipantSidebarContextMenu
            @close={{this.closeMenu}}
            @data={{this.menuData}}
          />
        </template>
      );
      assert
        .dom(".live-participant-sidebar-context-menu__send-file-btn")
        .doesNotExist();
    });

    test("hides file action when the service says the peer is unavailable", async function (assert) {
      this.owner.lookup("service:current-user").live_can_send_files = true;
      this.owner.lookup("service:live-webrtc").canSendFile = () => false;
      await render(
        <template>
          <LiveParticipantSidebarContextMenu
            @close={{this.closeMenu}}
            @data={{this.menuData}}
          />
        </template>
      );
      assert
        .dom(".live-participant-sidebar-context-menu__send-file-btn")
        .doesNotExist();
    });

    test("hides file action for self", async function (assert) {
      this.owner.lookup("service:current-user").live_can_send_files = true;
      this.menuData.isCurrentUser = true;
      await render(
        <template>
          <LiveParticipantSidebarContextMenu
            @close={{this.closeMenu}}
            @data={{this.menuData}}
          />
        </template>
      );
      assert
        .dom(".live-participant-sidebar-context-menu__send-file-btn")
        .doesNotExist();
    });

    test("kicks a bot without an expulsion dialog", async function (assert) {
      this.menuData.participant = {
        id: -2,
        username: "livekit_agent_bot",
        external_agent: true,
      };
      this.menuData.canManageRoom = true;
      let kicked = false;
      pretender.delete("/live/rooms/1/kick", (request) => {
        kicked = true;
        assert.strictEqual(
          request.requestBody,
          "user_id=-2",
          "sends only the bot ID"
        );
        return response(204);
      });
      await render(
        <template>
          <LiveParticipantSidebarContextMenu
            @close={{this.closeMenu}}
            @data={{this.menuData}}
          />
        </template>
      );

      await click(".live-participant-sidebar-context-menu__kick-btn");

      assert.true(kicked);
      assert.true(this.closed);
      assert.dom(".d-modal").doesNotExist();
    });

    test("offers only actions a reconnecting member can still receive", async function (assert) {
      this.menuData.room = { id: 1, room_type: "stage" };
      this.menuData.canManageRoom = true;
      this.menuData.participant = {
        id: 2,
        username: "bob",
        role: "participant",
        reconnecting: true,
      };
      await render(
        <template>
          <LiveParticipantSidebarContextMenu
            @close={{this.closeMenu}}
            @data={{this.menuData}}
          />
        </template>
      );

      assert
        .dom(".live-participant-sidebar-context-menu__invite-speak-btn")
        .doesNotExist("can't invite someone the server has lost");
      assert.dom(".live-participant-sidebar-context-menu__kick-btn").exists();
    });

    test("hides mute for everyone for a reconnecting speaker", async function (assert) {
      this.menuData.room = { id: 1, room_type: "stage" };
      this.menuData.canManageRoom = true;
      this.menuData.participant = {
        id: 2,
        username: "bob",
        role: "speaker",
        reconnecting: true,
      };
      await render(
        <template>
          <LiveParticipantSidebarContextMenu
            @close={{this.closeMenu}}
            @data={{this.menuData}}
          />
        </template>
      );

      assert
        .dom(".live-participant-sidebar-context-menu__force-mute-btn")
        .doesNotExist();

      delete this.menuData.participant.reconnecting;
      await render(
        <template>
          <LiveParticipantSidebarContextMenu
            @close={{this.closeMenu}}
            @data={{this.menuData}}
          />
        </template>
      );

      assert
        .dom(".live-participant-sidebar-context-menu__force-mute-btn")
        .exists("a present speaker can still be muted");
    });

    test("spotlights the participant for the viewer", async function (assert) {
      await render(
        <template>
          <LiveParticipantSidebarContextMenu
            @close={{this.closeMenu}}
            @data={{this.menuData}}
          />
        </template>
      );

      assert
        .dom(".live-participant-sidebar-context-menu__spotlight-btn")
        .hasText("Spotlight for me", "offers the local spotlight action");

      await click(".live-participant-sidebar-context-menu__spotlight-btn");

      assert.strictEqual(
        this.selectedParticipantId,
        2,
        "selects the menu's participant"
      );
      assert.true(this.closed, "closes the participant menu");
    });

    test("shows when the participant is already spotlighted", async function (assert) {
      this.menuData.isSpotlighted = true;

      await render(
        <template>
          <LiveParticipantSidebarContextMenu
            @close={{this.closeMenu}}
            @data={{this.menuData}}
          />
        </template>
      );

      assert
        .dom(".live-participant-sidebar-context-menu__spotlight-btn")
        .hasText("Remove from spotlight", "offers to remove the spotlight")
        .hasAttribute("aria-pressed", "true", "exposes the active state");
    });

    test("announces the mute shortcut on the current user's mic menu item", async function (assert) {
      const shortcut = formatShortcut("mod+d");
      const micButton = ".live-participant-sidebar-context-menu__mic-btn";
      this.menuData.isCurrentUser = true;

      await render(
        <template>
          <LiveParticipantSidebarContextMenu
            @close={{this.closeMenu}}
            @data={{this.menuData}}
          />
        </template>
      );

      assert
        .dom(micButton)
        .hasAttribute(
          "aria-keyshortcuts",
          shortcut.aria,
          "sets aria-keyshortcuts on the mic menu item"
        )
        .hasAttribute(
          "title",
          `${i18n("live.room.mic_on")} (${shortcut.label})`,
          "includes the mute shortcut in the mic menu item title"
        );

      this.owner.lookup("service:live-webrtc").pttEnabled = true;
      await settled();

      assert
        .dom(micButton)
        .doesNotHaveAttribute(
          "aria-keyshortcuts",
          "omits aria-keyshortcuts when Push to Talk is enabled"
        )
        .hasAttribute(
          "title",
          i18n("live.ptt.controlled_by_ptt"),
          "shows the PTT title when Push to Talk is enabled"
        );
    });
  }
);
