import { apiInitializer } from "discourse/lib/api";
import { PLATFORM_KEY_MODIFIER } from "discourse/services/keyboard-shortcuts";

export default apiInitializer((api) => {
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
});
