import Component from "@glimmer/component";
import { hash } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import ComboBox from "discourse/select-kit/components/combo-box";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

const QUERY_PARAM_VALUES = {
  solved: "yes",
  unsolved: "no",
  all: null,
};

const UX_VALUES = {
  yes: "solved",
  no: "unsolved",
};

export default class SolvedStatusFilter extends Component {
  static shouldRender(args, context, owner) {
    const router = owner.lookup("service:router");

    if (
      !context.siteSettings.show_filter_by_solved_status ||
      router.currentRouteName === "discovery.categories" ||
      args.editingCategory
    ) {
      return false;
    } else if (
      context.siteSettings.allow_solved_on_all_topics ||
      router.currentRouteName === "tag.show"
    ) {
      return true;
    } else {
      return (
        args.currentCategory?.custom_fields?.enable_accepted_answers === "true"
      );
    }
  }

  @service router;
  @service siteSettings;

  get statuses() {
    return ["all", "solved", "unsolved"].map((status) => {
      return {
        name: i18n(`solved.topic_status_filter.${status}`),
        value: status,
      };
    });
  }

  get status() {
    const queryParamValue = this.router.currentRoute.queryParams?.solved;
    return UX_VALUES[queryParamValue] || "all";
  }

  @action
  changeStatus(newStatus) {
    this.router.transitionTo({
      queryParams: { solved: QUERY_PARAM_VALUES[newStatus] },
    });
  }

  <template>
    {{#if this.siteSettings.solved_enabled}}
      <li>
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <DSelect
            class="solved-status-filter"
            @caretIcon={{hash closed="angle-right" open="angle-down"}}
            @clearMode="never"
            @onChange={{this.changeStatus}}
            @options={{this.statuses}}
            @texts={{hash ariaLabel=(i18n "solved.topic_status_filter.label")}}
            @value={{this.status}}
            @valueField="value"
            @variant="static"
          />
        {{else}}
          <ComboBox
            class="solved-status-filter"
            @content={{this.statuses}}
            @onChange={{this.changeStatus}}
            @options={{hash
              caretDownIcon="angle-right"
              caretUpIcon="angle-down"
            }}
            @value={{this.status}}
            @valueProperty="value"
          />
        {{/if}}
      </li>
    {{/if}}
  </template>
}
