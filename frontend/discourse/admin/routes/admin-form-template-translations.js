import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";
import FormTemplate from "discourse/admin/models/form-template";

export default class AdminFormTemplateTranslationsRoute extends AdminNewNavigationRoute {
  model(params) {
    return FormTemplate.findTranslations(params.id);
  }
}
