import Route from "@ember/routing/route";
import { ajax } from "discourse/lib/ajax";
import { userPath } from "discourse/lib/url";

export default class AdminApiKeysNewRoute extends Route {
  queryParams = {
    username: { refreshModel: true },
  };

  async model({ username }, transition) {
    const generatedApiKey = transition.data.generatedApiKey;
    const generatedApiKeyDetails = transition.data.generatedApiKeyDetails;
    delete transition.data.generatedApiKey;
    delete transition.data.generatedApiKeyDetails;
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
      generatedApiKeyDetails,
    };
  }

  resetController(controller, isExiting) {
    if (isExiting) {
      controller.set("username", null);
    }
  }
}
