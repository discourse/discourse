import Component from "@glimmer/component";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import { ADMIN_USER_ROUTES } from "discourse/admin/lib/admin-user-routes";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import { i18n } from "discourse-i18n";

// Reviewables show this table in the initial load, so it doesn't use
// `adminPageRouteName` (see `admin-user-routes`).
export default class IpLookupAccountsTable extends Component {
  @service siteSettings;

  get userRoute() {
    return this.siteSettings.admin_new_navigation
      ? ADMIN_USER_ROUTES.adminUser.route
      : "adminUser";
  }

  <template>
    <table class="ip-lookup-table">
      <thead>
        <tr>
          <th>{{i18n "ip_lookup.username"}}</th>
          <th>{{i18n "ip_lookup.trust_level"}}</th>
          <th>{{i18n "ip_lookup.read_time"}}</th>
          <th>{{i18n "ip_lookup.topics_entered"}}</th>
          <th>{{i18n "ip_lookup.post_count"}}</th>
        </tr>
      </thead>
      <tbody>
        {{#each @accounts as |account|}}
          <tr>
            <td class="user">
              <LinkTo @model={{account}} @route={{this.userRoute}}>
                {{dAvatar account imageSize="tiny"}}
                <span>{{account.username}}</span>
              </LinkTo>
            </td>
            <td>{{account.trustLevel.id}}</td>
            <td>{{account.time_read}}</td>
            <td>{{account.topics_entered}}</td>
            <td>{{account.post_count}}</td>
          </tr>
        {{/each}}
      </tbody>
    </table>
  </template>
}
