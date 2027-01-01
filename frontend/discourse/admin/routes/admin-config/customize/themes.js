import { loadConfigThemes } from "discourse/admin/lib/config-themes";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

export default class AdminConfigThemesAndComponentsThemesRoute extends DiscourseRoute {
  queryParams = {
    repoUrl: { replace: true },
    repoName: { replace: true },
  };

  async model(params) {
    return {
      themes: await loadConfigThemes(),
      repoUrl: params.repoUrl,
      repoName: params.repoName,
    };
  }

  titleToken() {
    return i18n("admin.config_areas.themes_and_components.themes.title");
  }
}
