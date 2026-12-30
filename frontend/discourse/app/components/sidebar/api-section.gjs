import Component from "@glimmer/component";
import { concat } from "@ember/helper";
import { service } from "@ember/service";
import curryComponent from "ember-curry-component";
import dDragAndDropSource from "discourse/ui-kit/modifiers/d-drag-and-drop-source";
import MoreSectionLink from "./more-section-link.gjs";
import MoreSectionLinks from "./more-section-links.gjs";
import Section from "./section.gjs";
import SectionLink from "./section-link.gjs";

export default class SidebarApiSection extends Component {
  @service capabilities;

  /**
   * A section that sets `linkDropEnabled` takes `moveLink` (a row dropped at a
   * new index) and `dropLink` (a web link dragged in). Its rows drag like a
   * custom section's, and not on touch-first devices.
   */
  get linkDragEnabled() {
    return this.args.section.linkDropEnabled && !this.capabilities.touchFirst;
  }

  // A section can opt out of collapsing in a panel whose sections collapse.
  get collapsable() {
    return this.args.section.collapsable ?? this.args.collapsable;
  }

  get moreLinks() {
    return this.args.section.filteredMoreLinks ?? [];
  }

  get moreLinksAtStart() {
    return this.args.section.moreLinksPosition === "start";
  }

  <template>
    {{#if @section.filtered}}
      <Section
        @activeLink={{@section.activeLink}}
        @collapsable={{this.collapsable}}
        @collapsedByDefault={{@section.collapsedByDefault}}
        @displaySection={{@section.displaySection}}
        @expanded={{@section.expanded}}
        @expandWhenActive={{@expandWhenActive}}
        @headerActions={{@section.actions}}
        @headerActionsIcon={{@section.actionsIcon}}
        @headerActionsInline={{@section.actionsInline}}
        @headerActive={{@section.headerActive}}
        @headerCurrent={{@section.headerCurrent}}
        @headerHref={{@section.headerHref}}
        @headerLinkName={{@section.headerLinkName}}
        @headerLinkText={{@section.text}}
        @headerLinkTitle={{@section.title}}
        @hideSectionHeader={{@section.hideSectionHeader}}
        @linkDropEnabled={{@section.linkDropEnabled}}
        @onHeaderClick={{@section.onHeaderClick}}
        @onLinkDrop={{@section.dropLink}}
        @onLinkMove={{@section.moveLink}}
        @persistentActions={{@section.persistentActions}}
        @scrollActiveLinkIntoView={{@scrollActiveLinkIntoView}}
        @sectionName={{@section.sectionKey}}
        @toggleExpanded={{@section.toggleExpanded}}
        @willDestroy={{@section.willDestroy}}
        as |linkDrop|
      >
        {{#if
          (and @section.emptyStateComponent (not @section.filteredItems.length))
        }}
          <@section.emptyStateComponent />
        {{/if}}

        {{#if this.moreLinksAtStart}}
          {{#if this.moreLinks}}
            {{#if @section.moreLinksInline}}
              {{#each this.moreLinks as |sectionLink|}}
                <MoreSectionLink
                  @scrollIntoView={{and
                    @scrollActiveLinkIntoView
                    (eq sectionLink @section.activeLink)
                  }}
                  @sectionLink={{sectionLink}}
                />
              {{/each}}
            {{else}}
              <MoreSectionLinks
                @hoistActiveLink={{@section.moreLinksHoistActiveLink}}
                @identifier={{concat "sidebar-more-" @section.sectionKey}}
                @scrollActiveLinkIntoView={{@scrollActiveLinkIntoView}}
                @sectionLinks={{this.moreLinks}}
                @toggleNavigationMenu={{@toggleNavigationMenu}}
                @triggerPrefixType={{@section.moreLinksTriggerPrefixType}}
                @triggerPrefixValue={{@section.moreLinksTriggerPrefixValue}}
                @triggerSuffixType={{@section.moreLinksTriggerSuffixType}}
                @triggerSuffixValue={{@section.moreLinksTriggerSuffixValue}}
                @triggerText={{@section.moreLinksTriggerText}}
              />
            {{/if}}
          {{/if}}
        {{/if}}

        {{#each @section.filteredItems key="key" as |item index|}}
          {{#if (eq item.type "section")}}
            <li class="sidebar-section-nested">
              <SidebarApiSection
                @collapsable={{@collapsable}}
                @expandWhenActive={{@expandWhenActive}}
                @scrollActiveLinkIntoView={{@scrollActiveLinkIntoView}}
                @section={{item.section}}
                @toggleNavigationMenu={{@toggleNavigationMenu}}
              />
            </li>
          {{else}}
            {{#let item.link as |link|}}
              <SectionLink
                class={{if
                  (eq linkDrop.linkDropIndex index)
                  "is-link-drop-before"
                }}
                data-sidebar-custom-link={{if @section.linkDropEnabled "true"}}
                @badgeText={{link.badgeText}}
                @content={{link.text}}
                @contentComponent={{if
                  link.contentComponent
                  (curryComponent
                    link.contentComponent
                    (hash status=link.contentComponentArgs)
                  )
                }}
                @contentCSSClass={{link.contentCSSClass}}
                @currentWhen={{link.currentWhen}}
                @didInsert={{link.didInsert}}
                @hoverAction={{link.hoverAction}}
                @hoverTitle={{link.hoverTitle}}
                @hoverType={{link.hoverType}}
                @hoverValue={{link.hoverValue}}
                @href={{link.href}}
                @linkClass={{link.classNames}}
                @linkName={{link.name}}
                @model={{link.model}}
                @models={{link.models}}
                @prefixBadge={{link.prefixBadge}}
                @prefixColor={{link.prefixColor}}
                @prefixCSSClass={{link.prefixCSSClass}}
                @prefixType={{link.prefixType}}
                @prefixValue={{link.prefixValue}}
                @query={{link.query}}
                @route={{link.route}}
                @scrollIntoView={{and
                  @scrollActiveLinkIntoView
                  (eq link @section.activeLink)
                }}
                @suffixArgs={{link.suffixArgs}}
                @suffixComponent={{link.suffixComponent}}
                @suffixCSSClass={{link.suffixCSSClass}}
                @suffixType={{link.suffixType}}
                @suffixValue={{link.suffixValue}}
                @suppressNativeDrag={{this.linkDragEnabled}}
                @title={{link.title}}
                @willDestroy={{link.willDestroy}}
                {{(if
                  this.linkDragEnabled
                  (modifier
                    dDragAndDropSource
                    type="sidebar-link"
                    data=(hash
                      sectionKey=@section.sectionKey
                      value=link.href
                      name=link.text
                      icon=link.prefixValue
                    )
                    effectAllowed="move"
                  )
                )}}
              />
            {{/let}}
          {{/if}}
        {{/each}}

        {{#unless this.moreLinksAtStart}}
          {{#if this.moreLinks}}
            {{#if @section.moreLinksInline}}
              {{#each this.moreLinks as |sectionLink|}}
                <MoreSectionLink
                  @scrollIntoView={{and
                    @scrollActiveLinkIntoView
                    (eq sectionLink @section.activeLink)
                  }}
                  @sectionLink={{sectionLink}}
                />
              {{/each}}
            {{else}}
              <MoreSectionLinks
                @hoistActiveLink={{@section.moreLinksHoistActiveLink}}
                @identifier={{concat "sidebar-more-" @section.sectionKey}}
                @scrollActiveLinkIntoView={{@scrollActiveLinkIntoView}}
                @sectionLinks={{this.moreLinks}}
                @toggleNavigationMenu={{@toggleNavigationMenu}}
                @triggerPrefixType={{@section.moreLinksTriggerPrefixType}}
                @triggerPrefixValue={{@section.moreLinksTriggerPrefixValue}}
                @triggerSuffixType={{@section.moreLinksTriggerSuffixType}}
                @triggerSuffixValue={{@section.moreLinksTriggerSuffixValue}}
                @triggerText={{@section.moreLinksTriggerText}}
              />
            {{/if}}
          {{/if}}
        {{/unless}}
      </Section>
    {{/if}}
  </template>
}
