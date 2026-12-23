import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { featurePath } from "discourse/admin/lib/admin-ia-feature-route";
import AdminDashboard from "discourse/admin/models/admin-dashboard";
import getURL from "discourse/lib/get-url";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

// How many problems need attention, on Home, with a link to them
// (Problem checks › Problems). Nothing when all is well.
export default class AdminHomeProblems extends Component {
  @tracked count = 0;

  problemsUrl = getURL(featurePath("problem-checks", "problems"));

  constructor() {
    super(...arguments);
    this.#load();
  }

  async #load() {
    try {
      this.count = (await AdminDashboard.fetchProblems()).problems?.length ?? 0;
    } catch {
      // Problem checks says why they can't load.
    }
  }

  <template>
    {{#if this.count}}
      <a class="admin-home__problems" href={{this.problemsUrl}}>
        {{dIcon "triangle-exclamation"}}
        {{i18n "admin.new_navigation.home.problems" count=this.count}}
      </a>
    {{/if}}
  </template>
}
