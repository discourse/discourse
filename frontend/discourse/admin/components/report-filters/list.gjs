import { concat, hash } from "@ember/helper";
import { service } from "@ember/service";
import FilterComponent from "discourse/admin/components/report-filters/filter";
import ComboBox from "discourse/select-kit/components/combo-box";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

export default class List extends FilterComponent {
  @service siteSettings;

  /** The choices as records. Reports may list them as plain strings. */
  get options() {
    return (this.args.filter.choices ?? []).map((choice) =>
      typeof choice === "string" ? { id: choice, name: choice } : choice
    );
  }

  /** The applied choice. A report's default can be a word that isn't one of its choices. */
  get value() {
    const value = this.args.filter.default;
    return this.options.some(({ id }) => id === value) ? value : null;
  }

  get hasNoneOption() {
    return this.args.filter.auto_insert_none_item !== false;
  }

  <template>
    <div ...attributes>
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if this.siteSettings.enable_new_select_controls}}
        <DSelect
          @clearMode={{unless this.hasNoneOption "never"}}
          @disabled={{@filter.disabled}}
          @noneOption={{this.hasNoneOption}}
          @onChange={{this.onChange}}
          @options={{this.options}}
          @texts={{hash
            ariaLabel=(i18n
              (concat "admin.dashboard.reports.filters." @filter.id ".label")
            )
            noneLabel=(i18n "admin.dashboard.report_filter_any")
          }}
          @value={{this.value}}
        />
      {{else}}
        <ComboBox
          @content={{@filter.choices}}
          @onChange={{this.onChange}}
          @options={{hash
            allowAny=@filter.allow_any
            autoInsertNoneItem=@filter.auto_insert_none_item
            filterable=true
            none="admin.dashboard.report_filter_any"
            disabled=@filter.disabled
          }}
          @value={{@filter.default}}
        />
      {{/if}}
    </div>
  </template>
}
