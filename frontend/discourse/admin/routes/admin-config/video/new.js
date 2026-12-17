import { ajax } from "discourse/lib/ajax";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminConfigVideoNewRoute extends DiscourseRoute {
  async model() {
    const data = await ajax("/admin/config/video/providers.json");
    return {
      provider: {
        name: "",
        adapter: data.adapters?.[0]?.name || "remote_transcoder",
        enabled: true,
        is_default: (data.video_providers || []).length === 0,
        source_retention_policy: "keep_forever",
        source_retention_days: 7,
        backup_to_store: false,
        config: {},
        configured_credential_keys: [],
      },
      adapters: data.adapters || [],
    };
  }
}
