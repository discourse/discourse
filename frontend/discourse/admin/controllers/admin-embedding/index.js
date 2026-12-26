import Controller, { inject as controller } from "@ember/controller";

export default class AdminEmbeddingIndexController extends Controller {
  @controller adminEmbedding;

  get embedding() {
    return this.adminEmbedding.embedding;
  }
}
