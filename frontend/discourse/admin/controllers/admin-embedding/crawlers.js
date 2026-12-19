import Controller, { inject as controller } from "@ember/controller";

export default class AdminEmbeddingCrawlersController extends Controller {
  @controller adminEmbedding;

  get embedding() {
    return this.adminEmbedding.embedding;
  }
}
