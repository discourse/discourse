import Component from "@glimmer/component";
import { assert } from "@ember/debug";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import DMenu from "discourse/float-kit/components/d-menu";
import type Site from "discourse/models/site";
import type PageHeaderActions from "discourse/services/page-header-actions";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import {
  DangerActionListItem,
  DangerButton,
  DefaultActionListItem,
  DefaultButton,
  type DPageActions,
  PrimaryButton,
  WrappedActionListItem,
  WrappedButton,
} from "discourse/ui-kit/d-page-action-button";
import DPageHeaderActions from "discourse/ui-kit/d-page-header-actions";
import dElement from "discourse/ui-kit/helpers/d-element";
import { i18n } from "discourse-i18n";

interface DPageSubheaderSignature {
  Args: {
    /** The title. */
    titleLabel?: string;

    /** A URL the title links to. */
    titleUrl?: string;

    /** The heading level of the title, from 1 to 6. Defaults to 2. */
    titleHeadingLevel?: number | null;

    /** A description shown under the title. Its markup is rendered. */
    descriptionLabel?: string;

    /** A URL linked after the description. */
    learnMoreUrl?: string;

    /**
     * Keeps the actions here when the page header takes them, for actions on
     * part of the page (a list's view) rather than all of it.
     */
    actionsInPlace?: boolean;

    /**
     * Leaves `actions` out of the page header, for an empty list whose empty
     * state has the same button. `moreActions` still show there.
     */
    hideHeaderActions?: boolean;

    /**
     * Whether `moreActions` sit in a menu in the page header, rather than
     * before the others. Defaults to `true`.
     */
    collapseMoreActions?: boolean;

    /** Skips the menu of `moreActions` there, for when it would be empty. */
    hideMoreActions?: boolean;

    /**
     * How the actions show on mobile in the page header. By default two or
     * more collapse into a menu; `buttons` keeps them, as for one that opens a
     * menu itself.
     */
    mobile?: "menu" | "buttons";
  };

  Blocks: {
    /**
     * The actions. They show in the page header when it takes them. On mobile,
     * they collapse into a menu.
     */
    actions: [actions: DPageActions];

    /**
     * The less used actions: before the others here, in a menu of their own
     * in the page header.
     */
    moreActions: [actions: DPageActions];
  };
}

export default class DPageSubheader extends Component<DPageSubheaderSignature> {
  @service declare pageHeaderActions: PageHeaderActions;
  @service declare site: Site;

  get inHeader() {
    return Boolean(!this.args.actionsInPlace && this.pageHeaderActions.slot);
  }

  get collapsesMoreActions() {
    return this.args.collapseMoreActions !== false;
  }

  /**
   * The element the title renders as. A subheader nested under another heading
   * needs to continue that heading structure rather than restart it at `h2`.
   *
   * @returns A component wrapping the heading tag.
   */
  get titleTag() {
    const level = this.args.titleHeadingLevel ?? 2;

    assert(
      `DPageSubheader @titleHeadingLevel must be 1-6, got ${level}`,
      Number.isInteger(level) && level >= 1 && level <= 6
    );

    return dElement(`h${level}`);
  }

  <template>
    {{#let (and (has-block "actions") this.inHeader) as |inHeader|}}
      {{#if
        (and inHeader (or (not @hideHeaderActions) (has-block "moreActions")))
      }}
        <DPageHeaderActions
          @hasMore={{and
            (has-block "moreActions")
            this.collapsesMoreActions
            (not @hideMoreActions)
          }}
          @mobile={{@mobile}}
        >
          <:default as |actions|>
            {{#unless this.collapsesMoreActions}}
              {{yield actions to="moreActions"}}
            {{/unless}}
            {{#unless @hideHeaderActions}}
              {{yield actions to="actions"}}
            {{/unless}}
          </:default>
          <:more as |actions|>{{yield actions to="moreActions"}}</:more>
        </DPageHeaderActions>
      {{/if}}

      {{#if (or @titleLabel @descriptionLabel (not inHeader))}}
        <div class="d-page-subheader">
          <div class="d-page-subheader__title-row">
            {{#if @titleLabel}}
              <this.titleTag class="d-page-subheader__title">
                {{#if @titleUrl}}
                  <a class="d-page-subheader__title-link" href={{@titleUrl}}>
                    {{@titleLabel}}
                  </a>
                {{else}}
                  {{@titleLabel}}
                {{/if}}
              </this.titleTag>
            {{/if}}
            {{#if (and (has-block "actions") (not inHeader))}}
              <div class="d-page-subheader__actions">
                {{#if this.site.mobileView}}
                  <DMenu
                    class="btn-small btn-default"
                    @icon="ellipsis-vertical"
                    @identifier="d-page-subheader-mobile-actions"
                    @title={{i18n "more_options"}}
                  >
                    <:content>
                      <DDropdownMenu class="d-page-subheader__mobile-actions">
                        {{#let
                          (hash
                            Primary=DefaultActionListItem
                            Default=DefaultActionListItem
                            Danger=DangerActionListItem
                            Wrapped=WrappedActionListItem
                          )
                          as |actions|
                        }}
                          {{yield actions to="moreActions"}}
                          {{yield actions to="actions"}}
                        {{/let}}
                      </DDropdownMenu>
                    </:content>
                  </DMenu>
                {{else}}
                  {{#let
                    (hash
                      Primary=PrimaryButton
                      Default=DefaultButton
                      Danger=DangerButton
                      Wrapped=WrappedButton
                    )
                    as |actions|
                  }}
                    {{yield actions to="moreActions"}}
                    {{yield actions to="actions"}}
                  {{/let}}
                {{/if}}
              </div>
            {{/if}}
          </div>

          {{#if @descriptionLabel}}
            <p class="d-page-subheader__description">
              {{trustHTML @descriptionLabel}}
              {{#if @learnMoreUrl}}
                <span class="d-page-subheader__learn-more">
                  {{trustHTML
                    (i18n "learn_more_with_link" url=@learnMoreUrl)
                  }}</span>
              {{/if}}
            </p>
          {{/if}}
        </div>
      {{/if}}
    {{/let}}
  </template>
}
