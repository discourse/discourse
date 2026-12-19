import Controller, { inject as controller } from "@ember/controller";
import { action } from "@ember/object";

export default class AdminEmbeddingNewController extends Controller {
  @controller adminEmbedding;

  @action
  addHost(host) {
    this.adminEmbedding.embedding.embeddable_hosts.push(host);
  }
}
