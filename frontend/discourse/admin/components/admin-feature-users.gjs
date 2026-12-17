import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import AdminUsersList from "discourse/admin/components/admin-users-list";
import DSegmentedControl from "discourse/components/d-segmented-control";
import { i18n } from "discourse-i18n";

const LISTS = [
  "active",
  "new",
  "staff",
  "suspended",
  "silenced",
  "staged",
  "bots",
];

// Spike: People › Users › All users is today's users list, in the tab.
export default class AdminFeatureUsers extends Component {
  @tracked query = "active";

  lists = LISTS.map((value) => ({
    value,
    label: i18n(`admin.users.nav.${value}`),
  }));

  @action
  selectList(value) {
    this.query = value;
  }

  <template>
    <div class="admin-feature-users">
      <DSegmentedControl
        class="admin-feature-users__lists"
        @items={{this.lists}}
        @name="admin-feature-users-list"
        @onSelect={{this.selectList}}
        @value={{this.query}}
      />
      {{#each (array this.query) key="@identity" as |query|}}
        <AdminUsersList @query={{query}} />
      {{/each}}
    </div>
  </template>
}
