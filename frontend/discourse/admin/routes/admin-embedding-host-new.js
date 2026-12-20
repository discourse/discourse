import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";
import { i18n } from "discourse-i18n";

export default class AdminEmbeddingHostNewRoute extends AdminNewNavigationRoute {
  model() {
    return this.store.find("embedding");
  }

  titleToken() {
    return i18n("admin.embedding.host_form.add_header");
  }
}
