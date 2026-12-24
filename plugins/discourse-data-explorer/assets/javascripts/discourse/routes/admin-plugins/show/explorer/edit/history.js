import { ajax } from "discourse/lib/ajax";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

export default class AdminPluginsExplorerHistory extends DiscourseRoute {
  model() {
    const queryId = this.modelFor("adminPlugins.show.explorer.edit");

    return ajax(
      `/admin/plugins/discourse-data-explorer/queries/${queryId}/versions`
    );
  }

  titleToken() {
    return i18n("explorer.history.title");
  }
}
