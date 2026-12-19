import FormTemplate from "discourse/admin/models/form-template";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminFormTemplateTranslationsRoute extends DiscourseRoute {
  model(params) {
    return FormTemplate.findTranslations(params.id);
  }
}
