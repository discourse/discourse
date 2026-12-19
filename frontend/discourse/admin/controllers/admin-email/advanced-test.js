import Controller from "@ember/controller";
import EmailAdvancedTestState from "discourse/admin/lib/email-advanced-test-state";

// The controller outlives the page, so the pasted email and its result are
// still there when the admin comes back.
export default class AdminEmailAdvancedTestController extends Controller {
  state = new EmailAdvancedTestState();
}
