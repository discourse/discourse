import { withPluginApi } from "discourse/lib/plugin-api";

export default {
  name: "event-registration-small-actions",

  initialize() {
    withPluginApi((api) => {
      api.addPostSmallActionIcon("event_registration_withdrawn", "user-xmark");
      api.addPostSmallActionIcon(
        "event_registration_withdrawn_unlinked",
        "user-xmark"
      );
      api.addPostSmallActionIcon(
        "event_registration_withdrawal_erased",
        "user-xmark"
      );
    });
  },
};
