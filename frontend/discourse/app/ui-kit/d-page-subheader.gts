import Component from "@glimmer/component";
import { assert } from "@ember/debug";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import type PageHeaderActions from "discourse/services/page-header-actions";
import type { DPageActions } from "discourse/ui-kit/d-page-action-button";
import DPageActionsBar from "discourse/ui-kit/d-page-actions";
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
     * Skips the actions block, including the mobile menu. A subheader left
     * with nothing to show renders nothing.
     */
    hideActions?: boolean;

    /** Skips the menu of less used actions, for when it would be empty. */
    hideMoreActions?: boolean;

    /**
     * Keeps the actions here when the page header takes them, for actions on
     * part of the page (a list's view) rather than all of it.
     */
    actionsInPlace?: boolean;

    /**
     * How the actions show on mobile. By default two or more collapse into a
     * menu; `buttons` keeps them, as for one that opens a menu itself.
     */
    mobile?: "menu" | "buttons";
  };

  Blocks: {
    /**
     * The actions, the main one last. They show in the page header when it
     * takes them. On mobile, two or more collapse into a menu, unless `@mobile`
     * says otherwise.
     */
    actions: [actions: DPageActions];

    /** The less used actions, always in a menu. */
    moreActions: [actions: DPageActions];
  };
}

export default class DPageSubheader extends Component<DPageSubheaderSignature> {
  @service declare pageHeaderActions: PageHeaderActions;

  get headerSlot() {
    return this.args.actionsInPlace ? null : this.pageHeaderActions.slot;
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
    {{#let (and (has-block "actions") (not @hideActions)) as |hasActions|}}
      {{#if hasActions}}
        {{#let this.headerSlot as |slot|}}
          {{#if slot}}
            {{#in-element slot insertBefore=null}}
              <DPageActionsBar
                class="d-page-subheader__actions"
                @hasMore={{and
                  (has-block "moreActions")
                  (not @hideMoreActions)
                }}
                @identifier="d-page-subheader-mobile-actions"
                @menuClass="d-page-subheader__mobile-actions"
                @mobile={{or @mobile "menu"}}
              >
                <:default as |actions|>{{yield actions to="actions"}}</:default>
                <:more as |actions|>{{yield actions to="moreActions"}}</:more>
              </DPageActionsBar>
            {{/in-element}}
          {{/if}}
        {{/let}}
      {{/if}}

      {{#let (and hasActions (not this.headerSlot)) as |showsActions|}}
        {{#if (or @titleLabel showsActions @descriptionLabel)}}
          <div class="d-page-subheader">
            {{#if (or @titleLabel showsActions)}}
              <div class="d-page-subheader__title-row">
                {{#if @titleLabel}}
                  <this.titleTag class="d-page-subheader__title">
                    {{#if @titleUrl}}
                      <a
                        class="d-page-subheader__title-link"
                        href={{@titleUrl}}
                      >
                        {{@titleLabel}}
                      </a>
                    {{else}}
                      {{@titleLabel}}
                    {{/if}}
                  </this.titleTag>
                {{/if}}
                {{#if showsActions}}
                  <DPageActionsBar
                    class="d-page-subheader__actions"
                    @hasMore={{and
                      (has-block "moreActions")
                      (not @hideMoreActions)
                    }}
                    @identifier="d-page-subheader-mobile-actions"
                    @menuClass="d-page-subheader__mobile-actions"
                    @mobile={{or @mobile "menu"}}
                  >
                    <:default as |actions|>{{yield
                        actions
                        to="actions"
                      }}</:default>
                    <:more as |actions|>{{yield
                        actions
                        to="moreActions"
                      }}</:more>
                  </DPageActionsBar>
                {{/if}}
              </div>
            {{/if}}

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
    {{/let}}
  </template>
}
