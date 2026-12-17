import Component from "@glimmer/component";
import { service } from "@ember/service";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

// Spike: tells admins which features moderators can use too.
export default class AdminFeatureModeratorBadge extends Component {
  @service currentUser;

  get shown() {
    return this.currentUser?.admin && this.args.item.moderator;
  }

  <template>
    {{#if this.shown}}
      <span
        class="admin-feature-card__badge --moderator"
        title={{i18n "admin.new_navigation.card.moderator_title"}}
      >{{dIcon "shield-halved"}}
        {{i18n "admin.new_navigation.card.moderator"}}</span>
    {{/if}}
  </template>
}
