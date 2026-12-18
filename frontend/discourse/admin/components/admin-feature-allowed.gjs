import Component from "@glimmer/component";
import { service } from "@ember/service";
import { i18n } from "discourse-i18n";

// Spike: renders an embedded page only when the current user has every
// `@permissions` flag (e.g. can_see_ip), like today's route guards.
export default class AdminFeatureAllowed extends Component {
  @service currentUser;

  get allowed() {
    return this.args.permissions.every((flag) => this.currentUser?.[flag]);
  }

  <template>
    {{#if this.allowed}}
      {{yield}}
    {{else}}
      <p class="admin-feature-tab__not-allowed">
        {{i18n "admin.new_navigation.tab.not_allowed"}}
      </p>
    {{/if}}
  </template>
}
