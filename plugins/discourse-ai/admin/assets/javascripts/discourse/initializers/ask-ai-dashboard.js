import { withPluginApi } from "discourse/lib/plugin-api";
import lazyComponent from "discourse/plugins/discourse-ai/discourse/lib/lazy-component";

const loadAskAiDashboard = () =>
  import("../../admin/components/dashboard/ask-ai.gjs");

const AskAiDashboard = lazyComponent(loadAskAiDashboard);

export default {
  name: "ask-ai-dashboard",

  initialize(container) {
    withPluginApi((api) => {
      api.registerAdminDashboardSection("ask_ai", AskAiDashboard);
    });

    if (container.lookup("service:site-settings").ai_ask_ai_enabled) {
      container.lookup("service:router").on("routeWillChange", (transition) => {
        if (transition.to?.name === "admin.dashboard") {
          loadAskAiDashboard().catch(() => {});
        }
      });
    }
  },
};
