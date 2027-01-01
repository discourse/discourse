import { tracked } from "@glimmer/tracking";
import Controller, { inject as controller } from "@ember/controller";

export default class AdminWatchedWordsActionController extends Controller {
  @controller adminWatchedWords;

  /** @type {string | null} */
  @tracked actionNameKey = null;
}
