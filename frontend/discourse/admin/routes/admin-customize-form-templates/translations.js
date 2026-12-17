import FormTemplate from "discourse/admin/models/form-template";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminCustomizeFormTemplatesTranslations extends DiscourseRoute {
  model(params) {
    return FormTemplate.findTranslations(params.id);
  }
}
