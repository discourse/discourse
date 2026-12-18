import Controller from "@ember/controller";
import EmailAdvancedTestState from "discourse/admin/lib/email-advanced-test-state";

export default class AdminEmailAdvancedTestController extends Controller {
  state = new EmailAdvancedTestState();
}
