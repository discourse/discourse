import { withPluginApi } from "discourse/lib/plugin-api";
import ChatChannelCardBlock from "../blocks/channel-card.gts";
import FeaturedChatChannelsBlock from "../blocks/featured-channels.gts";

export default {
  name: "chat:register-blocks",
  before: "freeze-block-registry",

  initialize() {
    withPluginApi((api) => {
      api.registerBlock(ChatChannelCardBlock);
      api.registerBlock(FeaturedChatChannelsBlock);
    });
  },
};
