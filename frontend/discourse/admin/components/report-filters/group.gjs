import { hash } from "@ember/helper";
import { service } from "@ember/service";
import FilterComponent from "discourse/admin/components/report-filters/filter";
import ComboBox from "discourse/select-kit/components/combo-box";
import DSelectGroup from "discourse/ui-kit/select/recipes/groups/d-select-group";
import { i18n } from "discourse-i18n";

export default class Group extends FilterComponent {
  @service site;
  @service siteSettings;

  get groupOptions() {
    return (this.site.groups || []).map((group) => {
      return { name: group["name"], value: group["id"] };
    });
  }

  get groupId() {
    return this.args.filter.default
      ? parseInt(this.args.filter.default, 10)
      : null;
  }

  <template>
    <div class="group-filter" ...attributes>
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if this.siteSettings.enable_new_select_controls}}
        <DSelectGroup
          @noneOption={{true}}
          @onChange={{this.onChange}}
          @texts={{hash noneLabel=(i18n "admin.dashboard.reports.groups")}}
          @value={{this.groupId}}
        />
      {{else}}
        <ComboBox
          @content={{this.groupOptions}}
          @onChange={{this.onChange}}
          @options={{hash
            allowAny=@filter.allow_any
            autoInsertNoneItem=@filter.auto_insert_none_item
            filterable=true
            none="admin.dashboard.reports.groups"
          }}
          @value={{this.groupId}}
          @valueProperty="value"
        />
      {{/if}}
    </div>
  </template>
}
