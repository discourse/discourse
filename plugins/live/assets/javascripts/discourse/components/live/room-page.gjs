import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { cancel, next, schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import DMenu from "discourse/float-kit/components/d-menu";
import { isTesting } from "discourse/lib/environment";
import { homepageNavigationDestination } from "discourse/lib/homepage-router-overrides";
import discourseLater from "discourse/lib/later";
import { prioritizeNameInUx } from "discourse/lib/settings";
import virtualElementFromPoint from "discourse/lib/virtual-element-from-point";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import {
  toggleFullscreen,
  trackFullscreen,
  trackFullscreenWithin,
} from "../../lib/live/fullscreen.js";
import { activeRingingEntries } from "../../lib/live/ringing.js";
import { speakQueue } from "../../lib/live/speak-queue.js";
import {
  isStageSpeaker,
  sortStageAudience,
} from "../../lib/live/stage-roles.js";
import {
  computeRoomGrid,
  trackGridSize,
} from "../../lib/live/video-grid-layout.js";
import watchRoom from "../../lib/live/watch-room.js";
import LiveInviteAgentButton from "../live-invite-agent-button.gjs";
import LiveParticipantSidebarContextMenu from "../live-participant-sidebar-context-menu.gjs";
import LiveConnectionDiagnosticsModal from "../modal/live-connection-diagnostics.gjs";
import LiveInviteUsersModal from "../modal/live-invite-users.gjs";
import LiveRoomInfoModal from "../modal/live-room-info.gjs";
import LiveCallControls from "./call-controls.gjs";
import LiveCallSubmenu from "./call-submenu.gjs";
import LiveCaptionOverlay from "./caption-overlay.gjs";
import LiveChatPanel from "./chat-panel.gjs";
import LiveLocalRecordingMenuItem from "./local-recording-menu-item.gjs";
import LiveReactionOverlay from "./reaction-overlay.gjs";
import LiveReactionPicker from "./reaction-picker.gjs";
import LiveRingingTile from "./ringing-tile.gjs";
import LiveRoomHeader from "./room-header.gjs";
import LiveSpeakQueue from "./speak-queue.gjs";
import LiveVideoTile from "./video-tile.gjs";

const ROOM_MENU = "live-room-menu";
const SUBMENU = "live-call-submenu";
// Keep in sync with the `live-room` path in live-route-map.js
const ROOM_PATH_PREFIX = "/live/r/";

const MOBILE_VIDEO_TILE_BUDGET = 4;
const LAYOUT_AUTO = "auto";
const LAYOUT_PRESENTATION = "presentation";
const LAYOUT_TILED = "tiled";
const LAYOUT_VIDEO_WAIT_MS = 300;

/**
 * Resolves once every video under `element` has a frame, or after `timeout`
 * ms, so a layout animation never flies empty tiles around.
 */
function videoFramesReady(element, timeout) {
  const pending = [...element.querySelectorAll("video")].filter(
    (video) => video.readyState < HTMLMediaElement.HAVE_CURRENT_DATA
  );
  if (!pending.length) {
    return Promise.resolve();
  }

  return Promise.race([
    Promise.all(
      pending.map(
        (video) =>
          new Promise((resolve) =>
            video.addEventListener("loadeddata", resolve, { once: true })
          )
      )
    ),
    new Promise((resolve) => setTimeout(resolve, timeout)),
  ]);
}

export default class LiveRoomPage extends Component {
  @service capabilities;
  @service currentUser;
  @service menu;
  @service modal;
  @service routeHistory;
  @service router;
  @service siteSettings;
  @service liveRooms;
  @service liveWebrtc;

  @tracked gridWidth = 0;
  @tracked gridHeight = 0;
  @tracked gridGap = 0;
  @tracked gridFullscreen = false;
  @tracked fullscreenWithin = false;
  // Stage rooms mirror a workshop: chat panel open, presenter featured.
  @tracked chatOpen = !!this.args.openChat || this.#isStageRoom;
  @tracked chatClosing = false;
  @tracked layoutMode = LAYOUT_AUTO;
  @tracked spotlightKey = null;

  /**
   * What the stage renders. It trails the resolved values so followLayout can
   * animate from the old arrangement; the template must read these.
   */
  @tracked shownLayout = this.resolvedLayout;
  @tracked shownFeaturedKey = this.featuredTileKey;

  // Ring windows expire by wall clock, which nothing tracked observes — a
  // coarse ticker re-evaluates them so "Calling…" tiles disappear on time.
  @tracked ringingClock = Date.now();

  gridElement = null;
  trackGridSize = trackGridSize;
  trackFullscreen = trackFullscreen;
  trackFullscreenWithin = trackFullscreenWithin;
  #chatCloseFallback = null;
  #ringingTicker = null;

  constructor() {
    super(...arguments);
    if (this.args.room?.ephemeral) {
      this.#ringingTicker = setInterval(() => {
        this.ringingClock = Date.now();
      }, 5000);
    }
  }

  willDestroy() {
    super.willDestroy(...arguments);
    clearInterval(this.#ringingTicker);
    cancel(this.#chatCloseFallback);
  }

  get #isStageRoom() {
    return this.args.room?.room_type === "stage";
  }

  get isStageRoom() {
    return this.#isStageRoom;
  }

  get speakQueueCount() {
    return speakQueue(this.room).length;
  }

  get room() {
    return (
      this.liveRooms.rooms.find((room) => room.id === this.args.room.id) ??
      this.args.room
    );
  }

  get connectionState() {
    return this.liveWebrtc.connectionStateFor(this.room.id);
  }

  get joined() {
    return this.connectionState === "connected";
  }

  get connecting() {
    return this.connectionState === "connecting";
  }

  get participants() {
    return this.room.active_participants || [];
  }

  get #ownParticipant() {
    return this.participants.find(
      (participant) => Number(participant?.id) === this.currentUser?.id
    );
  }

  get pendingSpeakInvitation() {
    if (!this.joined || !this.isStageRoom) {
      return null;
    }
    const own = this.#ownParticipant;
    if (!own || isStageSpeaker(own) || !own.speak_invited_at) {
      return null;
    }
    return {
      username: own.speak_invited_by || "",
      invitedAt: own.speak_invited_at,
    };
  }

  get stageParticipants() {
    if (!this.isStageRoom) {
      return this.participants;
    }
    return this.participants.filter(
      (participant) =>
        isStageSpeaker(participant) || this.#isPublishing(participant)
    );
  }

  get audienceParticipants() {
    if (!this.isStageRoom) {
      return [];
    }
    const listeners = this.participants.filter(
      (participant) =>
        !isStageSpeaker(participant) && !this.#isPublishing(participant)
    );
    return sortStageAudience(listeners).map((participant) => ({
      participant,
      isSelf: Number(participant.id) === this.currentUser?.id,
      displayName: prioritizeNameInUx(participant.name)
        ? participant.name
        : participant.username,
      handRaised: !!participant.hand_raised_at,
      invited: !!participant.speak_invited_at,
      reconnecting: participant.reconnecting === true,
    }));
  }

  get tiles() {
    const stageList = this.stageParticipants;
    const budget = this.capabilities.viewport.md
      ? Infinity
      : MOBILE_VIDEO_TILE_BUDGET;

    const rawTiles = [];
    for (const participant of stageList) {
      const isSelf = participant.id === this.currentUser?.id;
      const cameraOn = this.#isCameraOn(participant);
      const screenOn = this.#isSharingScreen(participant);

      if (screenOn) {
        rawTiles.push({
          key: `${participant.id}:screen`,
          participant,
          feedKind: "screen",
          isSelf,
          isPublishing: true,
        });
      }

      if (cameraOn || !screenOn) {
        rawTiles.push({
          key: String(participant.id),
          participant,
          feedKind: cameraOn ? "camera" : null,
          isSelf,
          isPublishing: cameraOn,
        });
      }
    }

    const videoTileKeys = new Set();

    // Whoever can take the stage gets live video first, so a featured feed is
    // never demoted to an avatar by cameras earlier in the roster.
    const spotlightTile = rawTiles.find((tile) => this.#matchesSpotlight(tile));
    const prioritized = [
      spotlightTile,
      ...rawTiles.filter((tile) => tile.feedKind === "screen" && !tile.isSelf),
      ...rawTiles.filter((tile) => tile.feedKind === "screen" && tile.isSelf),
      ...rawTiles,
    ];

    for (const tile of prioritized) {
      if (!tile) {
        continue;
      }
      if (videoTileKeys.size >= budget) {
        break;
      }
      if (tile.isPublishing) {
        videoTileKeys.add(tile.key);
      }
    }

    return rawTiles.map((tile) => ({
      key: tile.key,
      participant: tile.participant,
      feedKind: tile.feedKind,
      isSelf: tile.isSelf,
      showVideo: videoTileKeys.has(tile.key),
      spotlighted: this.#matchesSpotlight(tile),
    }));
  }

  get ringingEntries() {
    return activeRingingEntries(this.room, this.ringingClock);
  }

  /**
   * Excludes your own share: featuring it to yourself mirrors the screen back
   * into itself.
   */
  get remoteScreenSharers() {
    return this.participants.filter(
      (participant) =>
        this.#isSharingScreen(participant) &&
        participant.id !== this.currentUser?.id
    );
  }

  get featuredTile() {
    return (
      this.tiles.find((tile) => tile.spotlighted) ??
      this.tiles.find((tile) => tile.feedKind === "screen" && !tile.isSelf) ??
      this.tiles.find((tile) => tile.feedKind === "screen") ??
      this.tiles.find((tile) => tile.showVideo && !tile.isSelf) ??
      this.tiles.find((tile) => tile.showVideo) ??
      this.tiles.find((tile) =>
        ["moderator", "speaker"].includes(tile.participant.role)
      ) ??
      this.tiles[0]
    );
  }

  get featuredTileKey() {
    if (this.resolvedLayout !== LAYOUT_PRESENTATION) {
      return null;
    }
    return this.featuredTile?.key ?? null;
  }

  /**
   * Stays on the outgoing tile while a change waits to animate, so the
   * stage is not swapped underneath the old view.
   */
  get presentationTile() {
    return (
      this.tiles.find((tile) => tile.key === this.shownFeaturedKey) ??
      this.featuredTile
    );
  }

  get presentationRailTiles() {
    const featuredKey = this.presentationTile?.key;
    return this.tiles.filter((tile) => tile.key !== featuredKey);
  }

  get hasPresentationRail() {
    return (
      this.presentationRailTiles.length > 0 || this.ringingEntries.length > 0
    );
  }

  // In a one-to-one call your own camera is the least useful tile to you, so
  // it floats in a corner and the other person gets the whole stage.
  get pipTile() {
    if (
      !this.tiledLayout ||
      this.tiles.length !== 2 ||
      this.ringingEntries.length
    ) {
      return null;
    }
    return this.tiles.find((tile) => tile.isSelf) ?? null;
  }

  get gridTiles() {
    const pipKey = this.pipTile?.key;
    return this.tiles.filter((tile) => tile.key !== pipKey);
  }

  get autoLayout() {
    return this.layoutMode === LAYOUT_AUTO;
  }

  /**
   * The layout the room should show. Auto features a stage room's presenter, a
   * pinned tile, or another participant's screen share.
   */
  get resolvedLayout() {
    if (!this.autoLayout) {
      return this.layoutMode;
    }

    if (this.#isStageRoom || this.spotlightKey) {
      return LAYOUT_PRESENTATION;
    }

    return this.remoteScreenSharers.length ? LAYOUT_PRESENTATION : LAYOUT_TILED;
  }

  get tiledLayout() {
    return this.shownLayout === LAYOUT_TILED;
  }

  get presentationLayout() {
    return this.shownLayout === LAYOUT_PRESENTATION;
  }

  get #animatesLayout() {
    return (
      typeof document.startViewTransition === "function" &&
      !isTesting() &&
      !window.matchMedia("(prefers-reduced-motion: reduce)").matches
    );
  }

  get layoutOptions() {
    return [
      {
        id: LAYOUT_AUTO,
        name: i18n("live.video.layout_auto"),
        icon: "wand-magic-sparkles",
      },
      {
        id: LAYOUT_PRESENTATION,
        name: i18n("live.video.layout_presentation"),
        icon: "person-chalkboard",
      },
      {
        id: LAYOUT_TILED,
        name: i18n("live.video.layout_tiled"),
        icon: "table-cells",
      },
    ];
  }

  get layoutIcon() {
    if (this.autoLayout) {
      return "wand-magic-sparkles";
    }
    return this.presentationLayout ? "person-chalkboard" : "table-cells";
  }

  get gridFullscreenTitle() {
    return this.gridFullscreen
      ? i18n("live.video.exit_fullscreen")
      : i18n("live.video.fullscreen_all");
  }

  get gridStyle() {
    if (
      !this.tiledLayout ||
      !this.tiles.length ||
      !this.gridWidth ||
      !this.gridHeight
    ) {
      return null;
    }

    const grid = computeRoomGrid({
      width: this.gridWidth,
      height: this.gridHeight,
      count: this.gridTiles.length + this.ringingEntries.length,
      gap: this.gridGap,
    });

    if (!grid) {
      return null;
    }

    return trustHTML(
      `--live-tile-width: ${grid.tileWidth}px; --live-tile-height: ${grid.tileHeight}px; --live-grid-line-width: ${grid.lineWidth}px;`
    );
  }

  get chatAvailable() {
    return this.room.chat_available;
  }

  get chatVisible() {
    return this.chatOpen && this.joined && this.chatAvailable;
  }

  get canOpenChat() {
    return this.joined && this.chatAvailable && !this.chatVisible;
  }

  get chatRendered() {
    return this.chatVisible || this.chatClosing;
  }

  get canDiagnoseConnection() {
    return this.liveWebrtc.canDiagnoseConnection(this.room?.id);
  }

  @action
  toggleSpotlight(target) {
    let resolvedKey;
    if (typeof target === "number") {
      const match =
        this.tiles.find(
          (tile) => tile.participant.id === target && tile.feedKind === "screen"
        ) ?? this.tiles.find((tile) => tile.participant.id === target);
      resolvedKey = match?.key ?? String(target);
    } else {
      resolvedKey = target;
    }

    this.spotlightKey = this.spotlightKey === resolvedKey ? null : resolvedKey;

    // Auto already features a pinned tile and falls back once it is unpinned;
    // only a fixed tiled layout needs switching.
    if (this.layoutMode === LAYOUT_TILED) {
      this.layoutMode = LAYOUT_PRESENTATION;
    }
  }

  @action
  setLayoutMode(layoutMode) {
    this.spotlightKey = null;
    this.layoutMode = layoutMode;
  }

  /**
   * Moves the stage to the resolved layout, gliding each tile to its new spot
   * where view transitions are supported.
   */
  @action
  followLayout(element) {
    // Re-rendering the stage would unmount whatever is fullscreen and drop the
    // viewer out of it, so changes wait until fullscreen ends.
    if (
      this.fullscreenWithin ||
      (this.shownLayout === this.resolvedLayout &&
        this.shownFeaturedKey === this.featuredTileKey)
    ) {
      return;
    }

    if (!this.#animatesLayout) {
      this.#showResolvedLayout();
      return;
    }

    document.startViewTransition(async () => {
      if (this.isDestroying) {
        return;
      }
      // Read again: the layout may have moved on before the old view was
      // captured.
      this.#showResolvedLayout();
      await new Promise((resolve) => schedule("afterRender", resolve));
      await videoFramesReady(element, LAYOUT_VIDEO_WAIT_MS);
    });
  }

  @action
  reconcileSpotlight() {
    if (this.spotlightKey && !this.#hasTileKey(this.spotlightKey)) {
      this.spotlightKey = null;
    }
  }

  @action
  updateGridSize(width, height, gap) {
    this.gridWidth = width;
    this.gridHeight = height;
    this.gridGap = gap;
  }

  @action
  registerGrid(element) {
    this.gridElement = element;
  }

  @action
  autoJoinIfRequested() {
    if (!this.args.autoJoin) {
      return;
    }

    next(this, () => {
      if (this.isDestroying) {
        return;
      }

      // Consume the param so a refresh or back-navigation doesn't rejoin a
      // call the user has since left.
      this.router.transitionTo({ queryParams: { join: false } });

      if (!this.joined && !this.connecting) {
        this.joinRoom();
      }
    });
  }

  @action
  setFullscreenWithin(isFullscreen) {
    this.fullscreenWithin = isFullscreen;
  }

  @action
  setGridFullscreen(isFullscreen) {
    this.gridFullscreen = isFullscreen;
  }

  @action
  toggleGridFullscreen() {
    toggleFullscreen(this.gridElement);
  }

  @action
  joinRoom() {
    if (!this.currentUser) {
      getOwner(this).lookup("route:application").send("showLogin");
      return;
    }
    this.liveWebrtc.join(this.room);

    // `?widget` asks for the call to live in the floating widget, which is a
    // preference the join consumes, the same way `?chat` opens the chat panel.
    if (this.args.dockOnJoin) {
      this.liveWebrtc.setCallWidgetHidden(false);
      this.dockRoom();
    }
  }

  @action
  leaveRoom() {
    this.liveWebrtc.leave(this.room);
  }

  @action
  async acceptSpeakInvitation() {
    await this.liveWebrtc.acceptSpeakInvitation(this.room.id);
  }

  @action
  async declineSpeakInvitation() {
    await this.liveWebrtc.declineSpeakInvitation(this.room.id);
  }

  @action
  openAudienceMemberMenu(entry, event) {
    if (!this.joined) {
      return;
    }

    event.preventDefault();
    event.stopPropagation();
    const anchor =
      event.type === "contextmenu"
        ? virtualElementFromPoint(event.clientX, event.clientY)
        : event.target.closest(".live-room-page__audience-member");
    this.menu.show(anchor, {
      identifier: "live-participant-menu",
      component: LiveParticipantSidebarContextMenu,
      placement: "top-start",
      modalForMobile: true,
      data: {
        room: this.room,
        participant: entry.participant,
        canManageRoom: this.room?.can_manage,
        isCurrentUser: entry.isSelf,
      },
    });
  }

  @action
  dockRoom() {
    // Docking keeps the call and drops the page, so the user should get their
    // place back rather than a reset: return to where they came from, replacing
    // the room page so going back does not land on it again.
    //
    // Every room page is skipped, not just the current URL: consuming `?join`
    // leaves this room in the history under a different spelling, and returning
    // to it would look like docking did nothing.
    const previousURL = this.routeHistory.history.find(
      (url) => !url.startsWith(ROOM_PATH_PREFIX)
    );

    if (previousURL) {
      this.router.replaceWith(previousURL);
      return;
    }

    // Nothing to return to, e.g. the room page was opened directly.
    this.router.replaceWith(homepageNavigationDestination());
  }

  @action
  openChat() {
    this.setChatOpen(true);
  }

  @action
  closeChat() {
    this.setChatOpen(false);
  }

  setChatOpen(open) {
    cancel(this.#chatCloseFallback);
    if (open) {
      this.chatClosing = false;
    } else if (this.chatVisible) {
      // Keep the panel mounted while its exit animation plays; unmounting is
      // deferred to chatAnimationEnded. If the animation never runs (a theme
      // or user stylesheet can disable it outright), don't leave the panel
      // mounted forever.
      this.chatClosing = true;
      this.#chatCloseFallback = discourseLater(() => {
        this.chatClosing = false;
      }, 500);
    }
    this.chatOpen = open;
    this.router.transitionTo({ queryParams: { chat: open } });
  }

  @action
  chatAnimationEnded(event) {
    if (
      event.target === event.currentTarget &&
      event.animationName.endsWith("-out")
    ) {
      cancel(this.#chatCloseFallback);
      this.chatClosing = false;
    }
  }

  @action
  async openConnectionDiagnostics(closeMenu) {
    await closeMenu?.();
    this.modal.show(LiveConnectionDiagnosticsModal, {
      model: { room: this.room },
    });
  }

  @action
  async openRoomInfo(closeMenu) {
    await closeMenu?.();
    this.modal.show(LiveRoomInfoModal, { model: { room: this.room } });
  }

  @action
  async openInviteModal(closeMenu) {
    await closeMenu?.();
    this.modal.show(LiveInviteUsersModal, { model: { room: this.room } });
  }

  @action
  toggleFullscreenFromMenu(closeMenu) {
    this.toggleGridFullscreen();
    closeMenu?.();
  }

  @action
  dockAndClose(closeMenu) {
    closeMenu?.();
    this.dockRoom();
  }

  @action
  openLayoutMenu(_actionArg, event) {
    this.#openSubmenu(
      event,
      ROOM_MENU,
      [
        {
          id: LAYOUT_AUTO,
          label: i18n("live.video.layout_auto"),
          icon: "wand-magic-sparkles",
          selected: this.autoLayout,
        },
        {
          id: LAYOUT_PRESENTATION,
          label: i18n("live.video.layout_presentation"),
          icon: "person-chalkboard",
          selected: this.layoutMode === LAYOUT_PRESENTATION,
        },
        {
          id: LAYOUT_TILED,
          label: i18n("live.video.layout_tiled"),
          icon: "table-cells",
          selected: this.layoutMode === LAYOUT_TILED,
        },
      ],
      this.setLayoutMode
    );
  }

  #showResolvedLayout() {
    this.shownLayout = this.resolvedLayout;
    this.shownFeaturedKey = this.featuredTileKey;
  }

  #matchesSpotlight(tile) {
    return this.spotlightKey !== null && tile.key === this.spotlightKey;
  }

  #hasTileKey(key) {
    const isScreen = typeof key === "string" && key.endsWith(":screen");
    const participantId = isScreen ? key.slice(0, -":screen".length) : key;
    const participant = this.stageParticipants.find(
      (entry) => String(entry.id) === String(participantId)
    );
    if (!participant) {
      return false;
    }
    const cameraOn = this.#isCameraOn(participant);
    const screenOn = this.#isSharingScreen(participant);
    return isScreen ? screenOn : cameraOn || !screenOn;
  }

  #isCameraOn(participant) {
    if (participant.id === this.currentUser?.id) {
      return (
        this.liveWebrtc.localCameraActive ??
        this.liveWebrtc.localVideoKind === "camera"
      );
    }
    return (
      participant.is_video_on &&
      this.#hasVideoIfReconnecting(participant, "camera")
    );
  }

  #isPublishing(participant) {
    return this.#isCameraOn(participant) || this.#isSharingScreen(participant);
  }

  #isSharingScreen(participant) {
    if (participant.id === this.currentUser?.id) {
      return (
        (this.liveWebrtc.localScreenActive ??
          this.liveWebrtc.localVideoKind === "screen") ||
        !!this.liveWebrtc.isObsConnectedIn?.(this.room?.id)
      );
    }
    return (
      participant.is_screen_sharing &&
      this.#hasVideoIfReconnecting(participant, "screen")
    );
  }

  // A reconnecting member's publishing flags date from before they lapsed,
  // and a viewer who joined since has no peer to them, so only video that is
  // actually arriving earns them a video slot or the presentation.
  #hasVideoIfReconnecting(participant, kind = null) {
    if (!participant.reconnecting) {
      return true;
    }
    if (kind === "screen") {
      const screenStream = this.liveWebrtc.remoteScreenStreamFor?.(
        this.room.id,
        participant.id
      );
      if (screenStream?.getVideoTracks?.().length) {
        return true;
      }
      if (participant.is_video_on) {
        return false;
      }
    }
    const stream = this.liveWebrtc.remoteStreamFor(
      this.room.id,
      participant.id
    );
    return !!stream?.getVideoTracks?.().length;
  }

  // Opened programmatically (not a nested <DMenu>) so the trigger stays a
  // normal full-width menu item, matching core's channel context menu.
  #openSubmenu(event, parentMenu, items, onSelect) {
    // Anchor to the row button, not the clicked icon/label, so the submenu
    // opens flush to the row's right edge.
    const anchor = event.target.closest(".btn") ?? event.target;
    this.menu.show(anchor, {
      identifier: SUBMENU,
      groupIdentifier: SUBMENU,
      component: LiveCallSubmenu,
      placement: "right-start",
      offset: { mainAxis: 8, crossAxis: -5 },
      modalForMobile: true,
      data: {
        items,
        onSelect: (id) => {
          onSelect(id);
          this.menu.close(parentMenu);
        },
      },
    });
  }

  <template>
    <section
      class={{dConcatClass
        "live-room-page"
        (if this.chatVisible "--chat-open")
        (if this.presentationLayout "--presentation")
        (if this.tiledLayout "--tiled")
      }}
      {{watchRoom this.liveWebrtc this.room.id}}
      {{didInsert this.autoJoinIfRequested}}
      {{didUpdate
        this.reconcileSpotlight
        this.participants
        this.liveWebrtc.localCameraActive
        this.liveWebrtc.localScreenActive
      }}
      {{didUpdate
        this.followLayout
        this.resolvedLayout
        this.featuredTileKey
        this.fullscreenWithin
      }}
      {{this.trackFullscreenWithin this.setFullscreenWithin}}
    >

      <div class="live-room-page__main">
        <LiveRoomHeader
          @canOpenChat={{this.canOpenChat}}
          @onOpenChat={{this.openChat}}
          @room={{this.room}}
        />

        <div class="live-room-page__stage">
          {{#if this.pendingSpeakInvitation}}
            <div class="live-room-page__stage-invite" role="status">
              <span class="live-room-page__stage-invite-text">
                {{dIcon "microphone"}}
                {{i18n
                  "live.stage.invited_to_speak_banner"
                  username=this.pendingSpeakInvitation.username
                }}
              </span>
              <div class="live-room-page__stage-invite-actions">
                <DButton
                  class="btn-primary btn-small live-room-page__stage-invite-accept"
                  @action={{this.acceptSpeakInvitation}}
                  @icon="microphone"
                  @label="live.stage.join_stage"
                />
                <DButton
                  class="btn-default btn-small live-room-page__stage-invite-decline"
                  @action={{this.declineSpeakInvitation}}
                  @label="live.stage.decline_invitation"
                />
              </div>
            </div>
          {{/if}}
          {{#if this.tiles.length}}
            {{#if this.presentationLayout}}
              <div class="live-room-page__presentation">
                <div
                  class={{dConcatClass
                    "live-room-page__presentation-layout"
                    (if this.hasPresentationRail "--has-rail")
                  }}
                >
                  <div class="live-room-page__presentation-main">
                    <LiveVideoTile
                      @animatesLayout={{true}}
                      @feedKind={{this.presentationTile.feedKind}}
                      @isSelf={{this.presentationTile.isSelf}}
                      @onSpotlight={{this.toggleSpotlight}}
                      @participant={{this.presentationTile.participant}}
                      @room={{this.room}}
                      @showVideo={{this.presentationTile.showVideo}}
                      @spotlighted={{this.presentationTile.spotlighted}}
                      @tileKey={{this.presentationTile.key}}
                    />
                  </div>

                  {{#if this.hasPresentationRail}}
                    <div class="live-room-page__presentation-rail">
                      {{#each this.presentationRailTiles key="key" as |tile|}}
                        <LiveVideoTile
                          @animatesLayout={{true}}
                          @feedKind={{tile.feedKind}}
                          @isSelf={{tile.isSelf}}
                          @onSpotlight={{this.toggleSpotlight}}
                          @participant={{tile.participant}}
                          @room={{this.room}}
                          @showVideo={{tile.showVideo}}
                          @spotlighted={{tile.spotlighted}}
                          @tileKey={{tile.key}}
                        />
                      {{/each}}
                      {{#each this.ringingEntries key="user.id" as |entry|}}
                        <LiveRingingTile @user={{entry.user}} />
                      {{/each}}
                    </div>
                  {{/if}}
                </div>
              </div>
            {{else}}
              <div
                class="live-room-page__grid"
                style={{this.gridStyle}}
                {{didInsert this.registerGrid}}
                {{this.trackGridSize this.updateGridSize}}
                {{this.trackFullscreen this.setGridFullscreen}}
              >
                {{#if this.gridFullscreen}}
                  <DButton
                    class="btn-icon no-text live-room-page__fullscreen"
                    @action={{this.toggleGridFullscreen}}
                    @icon="discourse-compress"
                    @translatedAriaLabel={{this.gridFullscreenTitle}}
                    @translatedTitle={{this.gridFullscreenTitle}}
                  />
                {{/if}}
                <div class="live-room-page__tiles">
                  {{#each this.gridTiles key="key" as |tile|}}
                    <LiveVideoTile
                      @animatesLayout={{true}}
                      @feedKind={{tile.feedKind}}
                      @isSelf={{tile.isSelf}}
                      @onSpotlight={{this.toggleSpotlight}}
                      @participant={{tile.participant}}
                      @room={{this.room}}
                      @showVideo={{tile.showVideo}}
                      @spotlighted={{tile.spotlighted}}
                      @tileKey={{tile.key}}
                    />
                  {{/each}}
                  {{#each this.ringingEntries key="user.id" as |entry|}}
                    <LiveRingingTile @user={{entry.user}} />
                  {{/each}}
                </div>
                {{#if this.pipTile}}
                  <LiveVideoTile
                    class="live-room-page__pip"
                    @animatesLayout={{true}}
                    @feedKind={{this.pipTile.feedKind}}
                    @isSelf={{this.pipTile.isSelf}}
                    @onSpotlight={{this.toggleSpotlight}}
                    @participant={{this.pipTile.participant}}
                    @room={{this.room}}
                    @showVideo={{this.pipTile.showVideo}}
                    @spotlighted={{this.pipTile.spotlighted}}
                    @tileKey={{this.pipTile.key}}
                  />
                {{/if}}
              </div>
            {{/if}}
          {{else if this.audienceParticipants.length}}
            <div class="live-room-page__stage-empty">
              {{i18n "live.stage.stage_empty"}}
            </div>
          {{else}}
            <div class="live-room-page__empty">
              {{i18n "live.room_page.empty"}}
            </div>
          {{/if}}
          {{#if this.audienceParticipants.length}}
            <section
              aria-label={{i18n "live.stage.audience"}}
              class="live-room-page__audience"
            >
              <div class="live-room-page__audience-header">
                <span class="live-room-page__audience-title">
                  {{i18n
                    "live.stage.audience_count"
                    count=this.audienceParticipants.length
                  }}
                </span>
              </div>
              <div class="live-room-page__audience-list">
                {{#each
                  this.audienceParticipants key="participant.id"
                  as |entry|
                }}
                  <DButton
                    class={{dConcatClass
                      "btn-transparent live-room-page__audience-member"
                      (if entry.isSelf "--self")
                      (if entry.handRaised "--hand-raised")
                      (if entry.invited "--invited")
                      (if entry.reconnecting "--reconnecting")
                    }}
                    data-user-id={{entry.participant.id}}
                    @action={{this.openAudienceMemberMenu}}
                    @actionParam={{entry}}
                    @disabled={{not this.joined}}
                    @forwardEvent={{true}}
                    {{on "contextmenu" (fn this.openAudienceMemberMenu entry)}}
                  >
                    {{dAvatar entry.participant imageSize="small"}}
                    <span
                      class="live-room-page__audience-name"
                    >{{entry.displayName}}</span>
                    {{#if entry.handRaised}}
                      {{dIcon
                        "hand"
                        class="live-room-page__audience-hand"
                        title="live.participant.status_hand_raised"
                      }}
                    {{/if}}
                    {{#if entry.invited}}
                      <span class="live-room-page__audience-invited-badge">
                        {{i18n "live.stage.invited_badge"}}
                      </span>
                    {{/if}}
                    {{#if entry.reconnecting}}
                      <span class="live-room-page__audience-reconnecting-badge">
                        {{i18n "live.room.reconnecting"}}
                      </span>
                    {{/if}}
                  </DButton>
                {{/each}}
              </div>
            </section>
          {{/if}}
          {{#if this.joined}}
            <LiveCaptionOverlay @room={{this.room}} />
            <LiveReactionOverlay @room={{this.room}} />
          {{/if}}

          <footer class="live-room-page__controls">
            {{#if this.joined}}
              <LiveCallControls @room={{this.room}} />
              <LiveReactionPicker @room={{this.room}} />
              {{#if this.isStageRoom}}
                <DMenu
                  @ariaLabel={{i18n "live.stage.queue_title"}}
                  @identifier="live-speak-queue-menu"
                  @modalForMobile={{true}}
                  @placement="top-end"
                  @title={{i18n "live.stage.queue_title"}}
                  @triggerClass="btn-default live-speak-queue-trigger"
                >
                  <:trigger>
                    {{dIcon "list-ol"}}
                    {{#if this.speakQueueCount}}
                      <span
                        class="live-speak-queue-trigger__count"
                      >{{this.speakQueueCount}}</span>
                    {{/if}}
                  </:trigger>
                  <:content>
                    <LiveSpeakQueue @room={{this.room}} />
                  </:content>
                </DMenu>
              {{/if}}
              <DMenu
                @ariaLabel={{i18n "live.room.more"}}
                @icon="ellipsis-vertical"
                @identifier="live-room-menu"
                @modalForMobile={{true}}
                @placement="top-end"
                @title={{i18n "live.room.more"}}
                @triggerClass="btn-default"
              >
                <:content as |roomMenu|>
                  <DDropdownMenu as |dropdown|>
                    <LiveInviteAgentButton
                      @closeMenu={{roomMenu.close}}
                      @item={{dropdown.item}}
                      @room={{this.room}}
                    />
                    <LiveLocalRecordingMenuItem
                      @closeMenu={{roomMenu.close}}
                      @item={{dropdown.item}}
                      @room={{this.room}}
                    />
                    {{! TODO (select-kit-replacement-cleanup) }}
                    {{#if this.siteSettings.enable_new_select_controls}}
                      <dropdown.item>
                        <DSelect
                          class="live-room-page__layout-select"
                          @clearMode="never"
                          @icon={{this.layoutIcon}}
                          @iconField="icon"
                          @menuItem={{true}}
                          @onChange={{this.setLayoutMode}}
                          @options={{this.layoutOptions}}
                          @texts={{hash caption=(i18n "live.room.layout")}}
                          @value={{this.layoutMode}}
                          @variant="static"
                        />
                      </dropdown.item>
                    {{else}}
                      <dropdown.item>
                        <DButton
                          class="btn-transparent live-room-page__layout-trigger"
                          @action={{this.openLayoutMenu}}
                          @forwardEvent={{true}}
                          @icon={{this.layoutIcon}}
                          @label="live.room.layout"
                          @suffixIcon="angle-right"
                        />
                      </dropdown.item>
                    {{/if}}
                    <dropdown.item>
                      <DButton
                        class="btn-transparent"
                        @action={{fn this.dockAndClose roomMenu.close}}
                        @icon="picture-in-picture"
                        @label="live.room.widget_mode"
                      />
                    </dropdown.item>
                    {{#if (and this.tiledLayout this.tiles.length)}}
                      <dropdown.item>
                        <DButton
                          class="btn-transparent live-room-page__fullscreen-trigger"
                          @icon="discourse-expand"
                          @translatedLabel={{this.gridFullscreenTitle}}
                          {{on
                            "click"
                            (fn this.toggleFullscreenFromMenu roomMenu.close)
                          }}
                        />
                      </dropdown.item>
                    {{/if}}
                    {{#if this.room.can_invite}}
                      <dropdown.item>
                        <DButton
                          class="btn-transparent"
                          @action={{fn this.openInviteModal roomMenu.close}}
                          @icon="user-plus"
                          @label="live.invite.menu"
                        />
                      </dropdown.item>
                    {{/if}}
                    {{#if this.canDiagnoseConnection}}
                      <dropdown.item>
                        <DButton
                          class="btn-transparent live-connection-diagnostics-trigger"
                          @action={{fn
                            this.openConnectionDiagnostics
                            roomMenu.close
                          }}
                          @icon="stethoscope"
                          @label="live.connection_diagnostics.menu"
                        />
                      </dropdown.item>
                    {{/if}}
                    <dropdown.item>
                      <DButton
                        class="btn-transparent"
                        @action={{fn this.openRoomInfo roomMenu.close}}
                        @icon="circle-info"
                        @label="live.room.info"
                      />
                    </dropdown.item>
                  </DDropdownMenu>
                </:content>
              </DMenu>
              <DButton
                class="btn-danger live-room-page__leave"
                @action={{this.leaveRoom}}
                @icon="phone-slash"
                @label="live.room.leave"
              />
            {{else}}
              <DButton
                class="btn-primary live-room-page__join"
                @action={{this.joinRoom}}
                @disabled={{this.connecting}}
                @icon="phone"
                @isLoading={{this.connecting}}
                @label="live.room.join"
              />
            {{/if}}
          </footer>
        </div>
      </div>

      {{#if this.chatRendered}}
        <aside
          class={{dConcatClass
            "chat-side-panel"
            (if this.chatClosing "--closing")
          }}
          {{on "animationend" this.chatAnimationEnded}}
        >
          <LiveChatPanel @onClose={{this.closeChat}} @room={{this.room}} />
        </aside>
      {{/if}}

    </section>
  </template>
}
