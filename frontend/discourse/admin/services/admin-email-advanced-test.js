import Service from "@ember/service";
import EmailAdvancedTestState from "discourse/admin/lib/email-advanced-test-state";

// Email › Advanced test's pasted email and its result, shared by today's page
// and the feature tab and kept while the admin leaves and comes back.
export default class AdminEmailAdvancedTest extends Service {
  state = new EmailAdvancedTestState();
}
