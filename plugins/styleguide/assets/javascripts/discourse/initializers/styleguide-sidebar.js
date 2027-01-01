import { withPluginApi } from "discourse/lib/plugin-api";
import { resetMoreTopicsTab } from "../components/sections/organisms/more-topics.gjs";
import { resetDummyData } from "../lib/dummy-data.js";
import { resetStyleguide } from "../lib/styleguide.js";
import styleguideSidebarPanelBuilder from "../lib/styleguide-sidebar-panel.js";

export default {
  name: "styleguide-sidebar",

  initialize() {
    withPluginApi((api) => {
      api.addSidebarPanel(styleguideSidebarPanelBuilder);
    });
  },

  teardown() {
    resetDummyData();
    resetMoreTopicsTab();
    resetStyleguide();
  },
};
