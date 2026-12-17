import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";

export default class AdminApiKeysNewController extends Controller {
  @tracked username = null;

  queryParams = ["username"];
}
