import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import getURL from "discourse/lib/get-url";
import { homepageNavigationDestination } from "discourse/lib/homepage-router-overrides";
import { withPluginApi } from "discourse/lib/plugin-api";
import { i18n } from "discourse-i18n";
import LiveCreateRoomModal from "discourse/plugins/live/discourse/components/modal/live-create-room";
import LiveObsStreamModal from "discourse/plugins/live/discourse/components/modal/live-obs-stream";
import roomIcon from "../lib/live/room-icon.js";
import { unlockAudio } from "../lib/live/sound-effects.js";
import { isStageSpeaker } from "../lib/live/stage-roles.js";

const ROOM_PATH_PREFIX = "/live/r/";

function isCallableTarget(entity, currentUser) {
  if (!entity?.username) {
    return false;
  }

  if (entity.id != null && Number(entity.id) <= 0) {
    return false;
  }

  if (
    entity.id != null &&
    currentUser?.id != null &&
    Number(entity.id) === Number(currentUser.id)
  ) {
    return false;
  }

  return entity.username.toLowerCase() !== currentUser?.username?.toLowerCase();
}

function dockRoom(router, routeHistory, liveWebrtc) {
  liveWebrtc.setCallWidgetHidden(false);
  const previousURL = routeHistory?.history?.find(
    (url) => !url.startsWith(ROOM_PATH_PREFIX)
  );
  router.replaceWith(previousURL || homepageNavigationDestination());
}

async function toggleRaiseHand(roomId, handRaised, liveWebrtc) {
  try {
    await ajax(`/live/rooms/${roomId}/request_to_speak`, {
      type: handRaised ? "DELETE" : "POST",
      data: {
        participant_session_id: liveWebrtc.participantSessionIdFor(roomId),
      },
    });
  } catch (error) {
    popupAjaxError(error);
  }
}

function buildLiveCallActions({
  currentUser,
  liveWebrtc,
  modal,
  routeHistory,
  router,
}) {
  const room = liveWebrtc?.activeRoom;
  if (!liveWebrtc?.hasActiveRoom || !room) {
    return [];
  }

  const baseItem = {
    group: "live-call",
    groupLabel: i18n("live.command_center.active_call_group"),
    modes: ["default", "commands"],
    prioritized: true,
  };

  const ownParticipant = (room.active_participants || []).find(
    (participant) => Number(participant?.id) === Number(currentUser.id)
  );
  const isStageRoom = room.room_type === "stage";
  const isStageListener =
    isStageRoom && Boolean(ownParticipant) && !isStageSpeaker(ownParticipant);
  const hasPendingSpeakInvitation =
    isStageListener && Boolean(ownParticipant?.speak_invited_at);
  const handRaised = Boolean(ownParticipant?.hand_raised_at);
  const canToggleRaiseHand =
    isStageListener && (handRaised || room.speak_requests_enabled !== false);
  const canStepDown =
    isStageRoom &&
    ownParticipant?.role === "speaker" &&
    !currentUser.admin &&
    Number(room.creator_id) !== Number(currentUser.id);

  const items = [];

  if (hasPendingSpeakInvitation) {
    items.push(
      {
        ...baseItem,
        id: "live:call:accept-speak-invitation",
        label: i18n("live.stage.join_stage"),
        icon: "microphone",
        keywords: [
          "live",
          "call",
          "stage",
          "speak",
          "accept",
          "invitation",
          "join",
        ],
        perform: () => liveWebrtc.acceptSpeakInvitation(room.id),
      },
      {
        ...baseItem,
        id: "live:call:decline-speak-invitation",
        label: i18n("live.command_center.decline_stage_invitation"),
        icon: "xmark",
        keywords: ["live", "call", "stage", "speak", "decline", "invitation"],
        perform: () => liveWebrtc.declineSpeakInvitation(room.id),
      }
    );
  }

  if (liveWebrtc.canToggleMute) {
    items.push({
      ...baseItem,
      id: "live:call:toggle-mute",
      label: liveWebrtc.audioEnabled
        ? i18n("live.room.mic_on")
        : i18n("live.room.mic_off"),
      icon: liveWebrtc.audioEnabled ? "microphone-slash" : "microphone",
      shortcut: "mod+d",
      keywords: [
        "live",
        "call",
        "mute",
        "unmute",
        "mic",
        "microphone",
        "audio",
      ],
      perform: () => liveWebrtc.toggleMute(),
    });
  }

  if (canToggleRaiseHand) {
    items.push({
      ...baseItem,
      id: "live:call:toggle-raise-hand",
      label: handRaised
        ? i18n("live.stage.lower_hand")
        : i18n("live.stage.raise_hand"),
      icon: "hand",
      keywords: [
        "live",
        "call",
        "stage",
        "hand",
        "raise",
        "lower",
        "speak",
        "request",
      ],
      perform: () => toggleRaiseHand(room.id, handRaised, liveWebrtc),
    });
  }

  const cameraActive =
    liveWebrtc.localCameraActive ?? liveWebrtc.localVideoKind === "camera";
  if (
    liveWebrtc.videoAllowedIn(room) &&
    (cameraActive || liveWebrtc.canPublishCamera(room.id))
  ) {
    items.push({
      ...baseItem,
      id: "live:call:toggle-camera",
      label: cameraActive
        ? i18n("live.video.camera_off")
        : i18n("live.video.camera_on"),
      icon: cameraActive ? "video-slash" : "video",
      shortcut: liveWebrtc.canToggleCamera ? "mod+e" : undefined,
      keywords: ["live", "call", "camera", "video", "webcam"],
      perform: () => liveWebrtc.toggleCamera(),
    });
  }

  const screenShareActive =
    liveWebrtc.localScreenActive ?? liveWebrtc.localVideoKind === "screen";
  if (
    liveWebrtc.screenShareAllowedIn(room) &&
    liveWebrtc.screenShareSupported &&
    (screenShareActive || liveWebrtc.canPublishScreen(room.id))
  ) {
    items.push({
      ...baseItem,
      id: "live:call:toggle-screen-share",
      label: screenShareActive
        ? i18n("live.video.screen_share_stop")
        : i18n("live.video.screen_share_start"),
      icon: "display",
      keywords: ["live", "call", "screen", "share", "present", "display"],
      perform: () => liveWebrtc.toggleScreenShare(),
    });
  }

  if (liveWebrtc.canUseObsIngress?.(room.id)) {
    const obsActive = liveWebrtc.isObsActiveIn?.(room.id);
    items.push({
      ...baseItem,
      id: "live:call:obs-stream",
      label: obsActive
        ? i18n("live.obs.manage_stream")
        : i18n("live.obs.start_stream"),
      icon: "tower-broadcast",
      keywords: ["live", "call", "obs", "stream", "whip", "rtmp", "ingress"],
      perform: () => modal.show(LiveObsStreamModal, { model: { room } }),
    });
  }

  items.push({
    ...baseItem,
    id: "live:call:toggle-deafen",
    label: liveWebrtc.deafened
      ? i18n("live.room.deafen_off")
      : i18n("live.room.deafen_on"),
    icon: liveWebrtc.deafened ? "ear-listen" : "volume-xmark",
    keywords: ["live", "call", "deafen", "undeafen", "audio", "sound"],
    perform: () => liveWebrtc.toggleDeafen(),
  });

  if (liveWebrtc.subtitlesAvailable) {
    const transcribing = liveWebrtc.isTranscribingRoom(room.id);
    items.push(
      {
        ...baseItem,
        id: "live:call:toggle-captions",
        label: liveWebrtc.subtitlesEnabled
          ? i18n("live.caption_settings.turn_off")
          : i18n("live.caption_settings.turn_on"),
        icon: liveWebrtc.subtitlesEnabled
          ? "far-closed-captioning"
          : "closed-captioning",
        keywords: ["live", "call", "captions", "subtitles", "cc"],
        perform: () => liveWebrtc.toggleSubtitles(),
      },
      {
        ...baseItem,
        id: "live:call:toggle-transcript",
        label: transcribing
          ? i18n("live.transcript.stop")
          : i18n("live.transcript.start"),
        icon: transcribing ? "stop" : "far-file-lines",
        keywords: [
          "live",
          "call",
          "transcript",
          "transcribe",
          "record",
          "notes",
        ],
        perform: () => liveWebrtc.toggleTranscriptRecording(room.id),
      }
    );
  }

  const currentRoute = router?.currentRoute;
  const onActiveRoomPage =
    currentRoute?.name === "live-room" &&
    currentRoute?.params?.slug === room.slug;

  if (onActiveRoomPage) {
    items.push({
      ...baseItem,
      id: "live:call:picture-in-picture",
      label: i18n("live.room.widget_mode"),
      icon: "picture-in-picture",
      keywords: [
        "live",
        "call",
        "pip",
        "picture",
        "widget",
        "dock",
        "minimize",
      ],
      perform: () => dockRoom(router, routeHistory, liveWebrtc),
    });
  } else if (room.slug) {
    items.push({
      ...baseItem,
      id: "live:call:open-room",
      label: i18n("live.room.open_page"),
      icon: "discourse-expand",
      keywords: [
        "live",
        "call",
        "room",
        "open",
        "full",
        "view",
        "return",
        "back",
      ],
      perform: () => router.transitionTo("live-room", room.slug),
    });
  }

  items.push({
    ...baseItem,
    id: "live:call:leave",
    label: i18n("live.room.leave"),
    icon: "phone-slash",
    keywords: ["live", "call", "leave", "disconnect", "hang up", "exit", "end"],
    perform: () => liveWebrtc.leave(room),
  });

  if (canStepDown) {
    items.push({
      ...baseItem,
      id: "live:call:step-down",
      label: i18n("live.stage.step_down"),
      icon: "ear-listen",
      keywords: ["live", "call", "stage", "audience", "listener", "step down"],
      perform: () => liveWebrtc.stepDownFromStage(room.id),
    });
  }

  return items;
}

function mapLiveRoomToItem(room, groupLabel) {
  if (!room?.name || !room?.slug) {
    return null;
  }

  const participantKeywords = (room.active_participants || []).flatMap(
    (participant) => [participant?.username, participant?.name]
  );

  return {
    id: `live:room:${room.id}`,
    label: room.name,
    icon: roomIcon(room),
    url: getURL(`/live/r/${encodeURIComponent(room.slug)}`),
    group: "live",
    groupLabel,
    modes: ["default"],
    keywords: [
      room.name,
      room.slug,
      room.description_excerpt,
      room.room_type,
      "live",
      "voice",
      "room",
      ...participantKeywords,
    ].filter(Boolean),
  };
}

export default {
  name: "live-command-center",

  initialize(owner) {
    withPluginApi((api) => {
      const currentUser = api.getCurrentUser();
      const siteSettings = owner.lookup("service:site-settings");
      const site = owner.lookup("service:site");

      if (!siteSettings.live_enabled) {
        return;
      }

      if (!currentUser && !site.live_public_access) {
        return;
      }

      const roomsService = owner.lookup("service:live-rooms");
      const modal = owner.lookup("service:modal");

      if (currentUser) {
        const liveCalls = owner.lookup("service:live-calls");
        const liveWebrtc = owner.lookup("service:live-webrtc");
        const routeHistory = owner.lookup("service:route-history");
        const router = owner.lookup("service:router");

        api.registerCommandCenterProvider({
          id: "live-call",
          modes: ["default", "commands"],
          priority: 6,

          getItems() {
            return buildLiveCallActions({
              currentUser,
              liveWebrtc,
              modal,
              routeHistory,
              router,
            });
          },
        });

        api.registerValueTransformer(
          "command-center-entity-actions",
          ({ value, context: transformerContext }) => {
            if (!currentUser.live_can_start_call) {
              return value;
            }

            const { type, entity } = transformerContext || {};
            if (type !== "user" || !isCallableTarget(entity, currentUser)) {
              return value;
            }

            const actions = [...value];
            const adminIndex = actions.findIndex((action) =>
              action.id?.startsWith("user:admin:")
            );
            const insertAt = adminIndex === -1 ? actions.length : adminIndex;

            actions.splice(insertAt, 0, {
              id: `live:call:user:${entity.username}`,
              label: i18n("live.command_center.call_user", {
                username: entity.username,
              }),
              icon: "phone",
              keywords: [
                "live",
                "call",
                "voice",
                entity.username,
                entity.name,
              ].filter(Boolean),
              perform: async () => {
                unlockAudio();
                try {
                  await liveCalls.callUser(entity.username);
                } catch (error) {
                  popupAjaxError(error);
                }
              },
            });

            return actions;
          }
        );
      }

      api.registerCommandCenterProvider({
        id: "live-rooms",
        modes: ["default", "commands"],
        priority: 8,

        getItems(_query, context) {
          const scope = context?.scope;
          const groupLabel = i18n("live.command_center.group");
          const items = [];

          if (!scope || scope === "default") {
            for (const room of roomsService.rooms || []) {
              const item = mapLiveRoomToItem(room, groupLabel);
              if (item) {
                items.push(item);
              }
            }
          }

          if (currentUser && roomsService.canCreateRoom) {
            items.push({
              id: "live:create-room",
              label: i18n("live.command_center.create_room"),
              icon: "plus",
              group: "live",
              groupLabel,
              modes: ["default", "commands"],
              keywords: ["live", "voice", "room", "create", "new"],
              perform: () => modal.show(LiveCreateRoomModal),
            });
          }

          return items;
        },
      });

      api.registerCommandCenterProvider({
        id: "live-rooms-async",
        async: true,
        modes: ["default"],
        priority: 25,

        async getItems(query, context, signal) {
          const cleanTerm = (query || "").trim().replace(/^[#@>]\s*/, "");
          if (!cleanTerm) {
            return [];
          }

          if (roomsService.ready && !(roomsService.rooms || []).length) {
            try {
              await roomsService.ready;
            } catch {
              return [];
            }
          }

          if (signal?.aborted) {
            return [];
          }

          const groupLabel = i18n("live.command_center.group");
          const items = [];

          for (const room of roomsService.rooms || []) {
            const item = mapLiveRoomToItem(room, groupLabel);
            if (
              item &&
              (!context?.scoreCommandItem ||
                context.scoreCommandItem(item, cleanTerm))
            ) {
              items.push(item);
            }
          }

          return items;
        },
      });
    });
  },
};
