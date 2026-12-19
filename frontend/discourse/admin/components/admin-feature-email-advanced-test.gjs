import Component from "@glimmer/component";
import { service } from "@ember/service";
import AdminEmailAdvancedTest from "discourse/admin/components/admin-email-advanced-test";

/**
 * Email › Advanced test in its feature tab, with today's page's state.
 */
export default class AdminFeatureEmailAdvancedTest extends Component {
  @service adminEmailAdvancedTest;

  <template>
    <AdminEmailAdvancedTest @state={{this.adminEmailAdvancedTest.state}} />
  </template>
}
