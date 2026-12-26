import Component from "@glimmer/component";
import { service } from "@ember/service";
import type PageHeaderActions from "discourse/services/page-header-actions";
import type { DPageActions } from "discourse/ui-kit/d-page-action-button";
import DPageActionsBar from "discourse/ui-kit/d-page-actions";

interface DPageHeaderActionsSignature {
  Args: {
    /** Whether to show the `more` block. */
    hasMore?: boolean;

    /** How the actions show on mobile. Defaults to `menu`. */
    mobile?: "menu" | "buttons";
  };

  Blocks: {
    /** The actions, when the page header takes them. */
    default: [actions: DPageActions];

    /** The less used actions, in a menu. */
    more: [actions: DPageActions];

    /** What shows here when the page header doesn't take them. */
    inPlace: [];
  };
}

/**
 * A page's actions, shown in the page header when it takes them. On mobile,
 * two or more collapse into a menu, unless `@mobile` says otherwise.
 */
export default class DPageHeaderActions extends Component<DPageHeaderActionsSignature> {
  @service declare pageHeaderActions: PageHeaderActions;

  <template>
    {{#let this.pageHeaderActions.slot as |slot|}}
      {{#if slot}}
        {{#in-element slot insertBefore=null}}
          <DPageActionsBar
            class="d-page-subheader__actions"
            @hasMore={{@hasMore}}
            @identifier="d-page-subheader-mobile-actions"
            @menuClass="d-page-subheader__mobile-actions"
            @mobile={{or @mobile "menu"}}
          >
            <:default as |actions|>{{yield actions}}</:default>
            <:more as |actions|>{{yield actions to="more"}}</:more>
          </DPageActionsBar>
        {{/in-element}}
      {{else}}
        {{yield to="inPlace"}}
      {{/if}}
    {{/let}}
  </template>
}
