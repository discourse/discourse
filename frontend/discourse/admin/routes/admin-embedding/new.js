import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

export default class AdminEmbeddingNewRoute extends DiscourseRoute {
  model() {
    return this.modelFor("adminEmbedding");
  }

  titleToken() {
    return i18n("admin.embedding.host_form.add_header");
  }
}
