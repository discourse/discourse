import getURL from "discourse/lib/get-url";
import { withPluginApi } from "discourse/lib/plugin-api";
import { i18n } from "discourse-i18n";
import LiveCreateRoomModal from "discourse/plugins/live/discourse/components/modal/live-create-room";
import roomIcon from "../lib/live/room-icon.js";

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
