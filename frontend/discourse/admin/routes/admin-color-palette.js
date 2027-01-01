import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";
import ColorScheme from "discourse/admin/models/color-scheme";
import { ajax } from "discourse/lib/ajax";

export default class AdminColorPaletteRoute extends AdminNewNavigationRoute {
  async model(params) {
    try {
      return ColorScheme.create(
        await ajax(`/admin/config/colors/${params.palette_id}`)
      );
    } catch (e) {
      // eslint-disable-next-line no-console
      console.error(e);
      this.router.replaceWith("adminConfig.colorPalettes");
    }
  }

  serialize(model) {
    return { palette_id: model.get("id") };
  }
}
