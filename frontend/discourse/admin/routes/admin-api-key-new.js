import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";
import { ajax } from "discourse/lib/ajax";
import { userPath } from "discourse/lib/url";
import { i18n } from "discourse-i18n";

export default class AdminApiKeyNewRoute extends AdminNewNavigationRoute {
  queryParams = {
    username: { refreshModel: true },
  };

  async model({ username }, transition) {
    const generatedApiKey = transition.data.generatedApiKey;
    delete transition.data.generatedApiKey;
    const filteredUsername = username?.trim() || null;
    let user;
    if (filteredUsername) {
      try {
        ({ user } = await ajax(
          userPath(`${encodeURIComponent(filteredUsername)}.json`),
          {
            data: { skip_track_visit: true },
          }
        ));
      } catch (error) {
        if (error.jqXHR?.status !== 404) {
          throw error;
        }
      }
    }

    return {
      username: filteredUsername,
      user,
      generatedApiKey,
    };
  }

  resetController(controller, isExiting) {
    if (isExiting) {
      controller.set("username", null);
    }
  }

  titleToken() {
    return i18n("admin.config.api_keys.title");
  }
}
