import Controller from "@ember/controller";
import { service } from "@ember/service";

export default class AdminEmailAdvancedTestController extends Controller {
  @service adminEmailAdvancedTest;

  get state() {
    return this.adminEmailAdvancedTest.state;
  }
}
