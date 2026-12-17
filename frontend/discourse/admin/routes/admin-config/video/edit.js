import { ajax } from "discourse/lib/ajax";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminConfigVideoEditRoute extends DiscourseRoute {
  async model({ provider_id }) {
    const data = await ajax(
      `/admin/config/video/providers/${provider_id}.json`
    );
    return {
      provider: data.video_provider,
      adapters: data.adapters || [],
    };
  }
}
