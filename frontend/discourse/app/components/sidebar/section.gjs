import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { next } from "@ember/runloop";
import { service } from "@ember/service";
import { isEmpty } from "@ember/utils";
import { modifier } from "ember-modifier";
import DMenu from "discourse/float-kit/components/d-menu";
import DTooltip from "discourse/float-kit/components/d-tooltip";
import { bind } from "discourse/lib/decorators";
import { wantsNewWindow } from "discourse/lib/intercept-click";
import {
  getSidebarSectionContentId,
  openSidebarContextMenu,
} from "discourse/lib/sidebar/helpers";
import {
  linkDropEffectFor,
  WEB_LINK_ADOPTION,
  WEB_LINK_KINDS,
  webLinkPayload,
} from "discourse/lib/sidebar/link-drop";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dDragAndDropExternalTarget from "discourse/ui-kit/modifiers/d-drag-and-drop-external-target";
import dDragAndDropTarget from "discourse/ui-kit/modifiers/d-drag-and-drop-target";
import dDragDwell from "discourse/ui-kit/modifiers/d-drag-dwell";
import { i18n } from "discourse-i18n";
import SectionHeader from "./section-header.gjs";
import SectionLabel from "./section-label.gjs";

// A header action can open a menu rendered outside the sidebar.
const reflectExpandedMenu = modifier((button, [menus]) => {
  for (const menu of menus) {
    if (menu.expanded && menu.triggerElement === button) {
      button.setAttribute("aria-expanded", "true");
      return;
    }
  }
  button.removeAttribute("aria-expanded");
});

export default class SidebarSection extends Component {
  @service menu;
  @service router;
  @service sidebarState;
  @service site;

  /**
   * What the reader last did to a section whose heading is a link:
   * `{ open, current }`. It holds until they enter or leave the section.
   */
  @tracked headerLinkToggle;
  @tracked linkDropActive = false;
  @tracked linkDropIndex;
  @tracked linkDropLinkCount = 0;

  /** Whether this section is only open because a drag asked it to be. */
  #openedForDrag = false;

  constructor() {
    super(...arguments);

    this.router.on("routeDidChange", this, this.expandIfActive);
  }

  willDestroy() {
    super.willDestroy(...arguments);

    this.#collapseIfOpenedForDrag();
    this.router.off("routeDidChange", this, this.expandIfActive);

    this.args.willDestroy?.();
  }

  get activeExpanded() {
    return this.sidebarState.activeExpandedSections.has(this.args.sectionName);
  }

  set activeExpanded(value) {
    if (value) {
      this.sidebarState.activeExpandedSections.add(this.args.sectionName);
    } else {
      this.sidebarState.activeExpandedSections.delete(this.args.sectionName);
    }
  }

  get sidebarSectionContentId() {
    return getSidebarSectionContentId(this.args.sectionName);
  }

  get isActive() {
    return !!this.args.activeLink;
  }

  get displaySectionContent() {
    if (
      !this.args.collapsable ||
      this.args.hideSectionHeader ||
      !isEmpty(this.sidebarState.filter)
    ) {
      return true;
    }

    if (this.args.headerHref) {
      return this.headerLinkExpanded;
    }

    if (this.activeExpanded) {
      return true;
    }

    return !this.sidebarState.isSectionCollapsed(
      this.args.sectionName,
      this.args.collapsedByDefault
    );
  }

  get headerLinkCurrent() {
    return Boolean(this.args.headerCurrent);
  }

  /**
   * A section whose heading is a link is open while you are in it, so opening
   * another one closes it. Nothing is stored.
   */
  get headerLinkExpanded() {
    return this.headerLinkToggle?.current === this.headerLinkCurrent
      ? this.headerLinkToggle.open
      : this.headerLinkCurrent;
  }

  // The heading stands in for the current page's link while that is hidden.
  get headerLinkActive() {
    return !this.displaySectionContent && this.isActive;
  }

  // On phones the sidebar is a menu that a link closes, so a heading there
  // only opens and closes its section.
  get headerLinkOnlyToggles() {
    return (
      this.site.mobileView || this.headerLinkCurrent || this.headerLinkExpanded
    );
  }

  get linkDropAtEnd() {
    return this.linkDropActive && this.linkDropIndex === this.linkDropLinkCount;
  }

  get headerCaretIcon() {
    if (this.args.headerHref) {
      return this.displaySectionContent ? "angle-up" : "angle-down";
    }
    return this.displaySectionContent ? "angle-down" : "angle-right";
  }

  get showInlineHeaderActions() {
    return (
      this.args.headerActionsInline || this.args.headerActions?.length === 1
    );
  }

  get isMultipleHeaderActions() {
    return (
      !this.args.headerActionsInline && this.args.headerActions?.length > 1
    );
  }

  get displaySection() {
    if (this.args.displaySection === undefined) {
      return true;
    }

    return this.args.displaySection;
  }

  @bind
  expandIfActiveOnInsert() {
    if (isEmpty(this.sidebarState.filter)) {
      this.expandIfActive();
    }
  }

  @bind
  expandIfActive(transition) {
    if (transition?.isAborted) {
      return;
    }

    if (this.args.headerHref) {
      if (this.headerLinkToggle?.current !== this.headerLinkCurrent) {
        this.headerLinkToggle = undefined;
      }
      return;
    }

    this.activeExpanded = this.args.expandWhenActive && this.isActive;
  }

  @action
  toggleSectionDisplay(_, event) {
    this.activeExpanded = false;

    if (this.displaySectionContent) {
      this.sidebarState.collapseSection(this.args.sectionName);
    } else {
      this.sidebarState.resetLinkReveal(
        event.target.closest(".sidebar-sections")
      );
      this.sidebarState.expandSection(this.args.sectionName);
    }

    // remove focus from the toggle, but only on click
    if (!event.key) {
      document.activeElement.blur();
    }
  }

  @action
  clickHeaderLink(event) {
    if (wantsNewWindow(event) || !this.headerLinkOnlyToggles) {
      return;
    }

    event.preventDefault();
    this.headerLinkToggle = {
      open: !this.headerLinkExpanded,
      current: this.headerLinkCurrent,
    };
  }

  @action
  onRegisterApi(api) {
    this.dMenu = api;
  }

  @action
  handleHeaderActionClick(headerAction) {
    headerAction();
    this.dMenu.close();

    if (this.args.toggleNavigationMenu) {
      next(this.args.toggleNavigationMenu);
    }
  }

  /**
   * Files are their own drag with their own destinations, and a section only
   * knows what to do with a URL. Gated here rather than by leaving the target
   * off, so a section that becomes droppable mid-drag does not have to register
   * one halfway through.
   */
  @action
  canDropLink({ source }) {
    if (!this.args.linkDropEnabled) {
      return false;
    }
    if (source.type === "sidebar-link") {
      return true;
    }
    return !webLinkPayload(source).containsFiles();
  }

  @action
  linkDropEffect({ source }) {
    return linkDropEffectFor(source);
  }

  /**
   * Tracks where in this section's links a drop would land.
   *
   * The section is the drop target, not the rows: a link row is not somewhere a
   * drop can land in its own right, it only marks an offset within the section
   * the drop is already going to. So the position is measured here against the
   * rows rather than delegated to a target on each of them.
   */
  @action
  trackLinkDrop({ source, location, element }) {
    // A drag carrying only text may well turn out to hold nothing droppable, so
    // the insertion point stays hidden until the drag declares a real URL. A
    // registered row drag has no native payload to ask; it always qualifies.
    this.linkDropActive =
      source.type === "sidebar-link" || webLinkPayload(source).containsURLs();

    if (!this.linkDropActive) {
      this.linkDropIndex = undefined;
      return;
    }

    if (!this.displaySectionContent) {
      // Reporting a position here would be inventing one: there is nothing on
      // screen for the pointer to be above or below, and an index of 0 would
      // put the link ahead of links the user cannot see. Leaving it unset
      // appends, until dwelling opens the section and the rows can be measured.
      this.linkDropIndex = undefined;
      this.linkDropLinkCount = 0;
      return;
    }

    const links = Array.from(
      element.querySelectorAll("[data-sidebar-custom-link]")
    );
    const { clientY } = location.current.input;
    const index = links.findIndex((link) => {
      const { top, height } = link.getBoundingClientRect();
      return clientY < top + height / 2;
    });

    this.linkDropLinkCount = links.length;
    this.linkDropIndex = index === -1 ? links.length : index;
  }

  @action
  clearLinkDrop() {
    this.linkDropLinkCount = 0;
    this.linkDropActive = false;
    this.linkDropIndex = undefined;
  }

  @action
  dropLink({ source }) {
    const linkDropIndex = this.linkDropIndex;
    this.clearLinkDrop();
    if (source.type === "sidebar-link") {
      this.args.onLinkMove?.(source.data, linkDropIndex);
      return;
    }
    // Unwrapped here so `onLinkDrop` keeps taking a decorated payload whichever
    // target reported the drop, and the section model needs no change.
    this.args.onLinkDrop?.(webLinkPayload(source), linkDropIndex);
  }

  /**
   * Arms the open-on-hover dwell: only for a drag carrying a real URL, and
   * only while this section is closed. An open section has nothing to reveal.
   */
  @action
  canDwellToOpen({ source }) {
    if (this.displaySectionContent || !this.canDropLink({ source })) {
      return false;
    }
    if (source.type === "sidebar-link") {
      return true;
    }
    return webLinkPayload(source).containsURLs();
  }

  /**
   * Opens this section once a link has dwelled over it long enough, the way a
   * folder opens under a file held over it.
   *
   * Uses the transient active-expansion rather than the collapse toggle, so a
   * drag that wanders off again leaves no trace in the stored collapsed state.
   */
  @action
  openForLinkDwell() {
    this.#openedForDrag = true;
    this.activeExpanded = true;
  }

  /**
   * Closes the section again when the dwell ends without a drop landing in
   * it. A drop here keeps it open: the link the user just added is inside,
   * and closing would hide the result of their own drop.
   */
  @action
  endLinkDwell({ droppedHere }) {
    if (droppedHere) {
      this.#openedForDrag = false;
      return;
    }

    this.#collapseIfOpenedForDrag();
  }

  #collapseIfOpenedForDrag() {
    if (this.#openedForDrag) {
      this.#openedForDrag = false;
      this.activeExpanded = false;
    }
  }

  <template>
    {{#if this.displaySection}}
      <div
        class={{dConcatClass
          "sidebar-section"
          "sidebar-section-wrapper"
          (if this.linkDropActive "is-link-drop-active")
          (if
            this.displaySectionContent
            "sidebar-section--expanded"
            "sidebar-section--collapsed"
          )
          (if @persistentActions "sidebar-section--persistent-actions")
        }}
        data-section-name={{@sectionName}}
        ...attributes
        {{didInsert this.expandIfActiveOnInsert}}
        {{dDragAndDropExternalTarget
          accepts=WEB_LINK_KINDS
          canDrop=this.canDropLink
          dropEffect="copy"
          indicator=false
          onDragEnter=this.trackLinkDrop
          onDrag=this.trackLinkDrop
          onDragLeave=this.clearLinkDrop
          onDrop=this.dropLink
        }}
        {{! The same drop, for a link the browser started dragging from this
            page rather than from outside the window. }}
        {{dDragAndDropTarget
          accepts="sidebar-link"
          adopts=WEB_LINK_ADOPTION
          canDrop=this.canDropLink
          dropEffect=this.linkDropEffect
          indicator=false
          onDragEnter=this.trackLinkDrop
          onDrag=this.trackLinkDrop
          onDragLeave=this.clearLinkDrop
          onDrop=this.dropLink
        }}
        {{dDragDwell
          types=(array WEB_LINK_ADOPTION.type "sidebar-link")
          externalKinds=WEB_LINK_KINDS
          canDwell=this.canDwellToOpen
          onDwell=this.openForLinkDwell
          onDwellEnd=this.endLinkDwell
        }}
      >
        {{#unless @hideSectionHeader}}
          <div
            class="sidebar-section-header-wrapper sidebar-row"
            {{on "contextmenu" openSidebarContextMenu}}
          >
            <SectionHeader
              @collapsable={{@collapsable}}
              @href={{@headerHref}}
              @isActive={{if @headerHref this.headerLinkActive this.isActive}}
              @isExpanded={{this.displaySectionContent}}
              @keepOpen={{this.headerLinkOnlyToggles}}
              @linkName={{@headerLinkName}}
              @onLinkClick={{this.clickHeaderLink}}
              @sidebarSectionContentId={{this.sidebarSectionContentId}}
              @toggleSectionDisplay={{this.toggleSectionDisplay}}
            >
              {{#if @collapsable}}
                <span class="sidebar-section-header-caret">
                  {{dIcon this.headerCaretIcon}}
                </span>
              {{/if}}

              <SectionLabel @heading={{true}}>{{@headerLinkText}}</SectionLabel>

              {{#if @indicatePublic}}
                <DTooltip
                  class="sidebar-section-header-global-indicator"
                  @icon="globe"
                >
                  <span
                    class="sidebar-section-header-global-indicator__content"
                  >
                    {{dIcon "shield-halved"}}
                    {{i18n "sidebar.sections.global_section"}}
                  </span>
                </DTooltip>
              {{/if}}
            </SectionHeader>

            {{#if this.showInlineHeaderActions}}
              {{#each @headerActions key="@index" as |headerAction|}}
                <button
                  aria-label={{headerAction.title}}
                  class="sidebar-section-header-button btn-icon btn-flat"
                  data-sidebar-action-id={{headerAction.id}}
                  data-sidebar-context-menu={{if
                    (eq headerAction.type "menu")
                    "true"
                  }}
                  disabled={{headerAction.disabled}}
                  title={{headerAction.title}}
                  type="button"
                  {{reflectExpandedMenu this.menu.registeredMenus}}
                  {{on "click" headerAction.action}}
                >
                  {{dIcon (or headerAction.icon @headerActionsIcon)}}
                </button>
              {{/each}}
            {{/if}}

            {{#if this.isMultipleHeaderActions}}
              <DMenu
                class="sidebar-section-header-dropdown btn-flat"
                data-sidebar-context-menu
                @icon="ellipsis-vertical"
                @identifier="sidebar-section-header-dropdown-menu"
                @onRegisterApi={{this.onRegisterApi}}
                @title={{i18n "more_options"}}
              >
                <:content>
                  <DDropdownMenu as |dropdown|>
                    {{#each @headerActions as |headerAction|}}
                      <dropdown.item>
                        <DButton
                          class="btn-transparent sidebar-section-header-dropdown__item"
                          data-menu-option-id={{headerAction.id}}
                          @action={{fn
                            this.handleHeaderActionClick
                            headerAction.action
                          }}
                          @icon={{headerAction.icon}}
                          @translatedLabel={{headerAction.title}}
                        />
                      </dropdown.item>
                    {{/each}}
                  </DDropdownMenu>
                </:content>
              </DMenu>
            {{/if}}
          </div>
        {{/unless}}

        {{#if this.displaySectionContent}}
          <ul
            class="sidebar-section-content"
            id={{this.sidebarSectionContentId}}
          >
            {{yield (hash linkDropIndex=this.linkDropIndex)}}
          </ul>
        {{/if}}

        {{#if this.linkDropAtEnd}}
          <div
            aria-hidden="true"
            class="sidebar-section-link-drop-indicator"
          ></div>
        {{/if}}
      </div>
    {{/if}}
  </template>
}
