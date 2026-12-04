import { withPluginApi } from "discourse/lib/plugin-api";
import { PLATFORM_KEY_MODIFIER } from "discourse/services/keyboard-shortcuts";

function isEditableElement(element) {
  if (!(element instanceof Element)) {
    return false;
  }

  const tag = element.tagName;
  return (
    tag === "INPUT" ||
    tag === "TEXTAREA" ||
    tag === "SELECT" ||
    element.isContentEditable ||
    !!element.closest('[contenteditable="true"]')
  );
}

export default {
  name: "live-keyboard-shortcuts",
  // The contextual camera shortcut wraps Chat's formatting shortcut when available.
  after: require.has(
    "discourse/plugins/chat/discourse/initializers/chat-keyboard-shortcuts"
  )
    ? ["inject-objects", "chat-keyboard-shortcuts"]
    : "inject-objects",

  initialize() {
    withPluginApi((api) => {
      const currentUser = api.getCurrentUser();
      const siteSettings = api.container.lookup("service:site-settings");

      if (!currentUser || !siteSettings.live_enabled) {
        return;
      }

      api.addKeyboardShortcut(
        `${PLATFORM_KEY_MODIFIER}+d`,
        (event) => {
          const liveWebrtc = api.container.lookup("service:live-webrtc");
          if (!liveWebrtc?.canToggleMute) {
            return;
          }

          event.preventDefault();
          event.stopPropagation();

          if (event.repeat) {
            return;
          }

          liveWebrtc.toggleMute();
        },
        {
          global: true,
          help: {
            category: "live",
            name: "live.toggle_mute",
            definition: {
              keys1: ["mod", "d"],
            },
          },
        }
      );

      api.addKeyboardShortcut(
        `${PLATFORM_KEY_MODIFIER}+e`,
        (event) => {
          event.preventDefault();
          event.stopPropagation();

          if (event.repeat) {
            return;
          }

          api.container.lookup("service:live-webrtc")?.toggleCamera();
        },
        {
          context: (event) => {
            if (
              isEditableElement(event?.target) ||
              isEditableElement(document.activeElement)
            ) {
              return false;
            }

            return !!api.container.lookup("service:live-webrtc")
              ?.canToggleCamera;
          },
          help: {
            category: "live",
            name: "live.toggle_camera",
            definition: {
              keys1: ["mod", "e"],
            },
          },
        }
      );
    });
  },
};
