import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import willDestroy from "@ember/render-modifiers/modifiers/will-destroy";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import CreateButton from "discourse/components/mobile-tab-bar/create-button";
import MenuButton from "discourse/components/mobile-tab-bar/menu-button";
import Tab from "discourse/components/mobile-tab-bar/tab";
import htmlClass from "discourse/helpers/html-class";
import { routeWithin } from "discourse/lib/mobile-tab-bar";
import { SCROLLED_DOWN } from "discourse/services/scroll-direction";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dOnResize from "discourse/ui-kit/modifiers/d-on-resize";
import dScrollEdges from "discourse/ui-kit/modifiers/d-scroll-edges";
import { i18n } from "discourse-i18n";

// How many section tabs the row shows at once, plus the fraction of the next
// one it leaves in sight as a scroll cue
const VISIBLE_TAB_SLOTS = 4;
const PEEK_SLOT_RATIO = 0.5;

export default class MobileTabBar extends Component {
  @service capabilities;
  @service composer;
  @service mobileTabBar;
  @service router;
  @service scrollDirection;

  // Measured, so it rides along in the row's own style attribute; writing it
  // through `element.style` would be wiped whenever that attribute is set again
  @tracked tabSlot = 0;

  get isVisible() {
    return this.mobileTabBar.enabled && !this.composer.isOpen;
  }

  get tabsStyle() {
    if (this.tabSlot <= 0) {
      return null;
    }

    return trustHTML(
      `--mobile-tab-bar-tab-slot: ${this.tabSlot}px; --mobile-tab-bar-fade-width: ${Math.round(
        this.tabSlot * PEEK_SLOT_RATIO
      )}px;`
    );
  }

  get isTopic() {
    return routeWithin(this.router.currentRoute, "topic");
  }

  get #scrolledDown() {
    return this.scrollDirection.lastScrollDirection === SCROLLED_DOWN;
  }

  get viewsTucked() {
    return this.#scrolledDown && this.mobileTabBar.barTabs.length > 0;
  }

  get topicControlsTucked() {
    return this.#scrolledDown && this.isTopic;
  }

  @action
  registerViewsSlot(element) {
    this.mobileTabBar.viewsSlot = element;
  }

  @action
  unregisterViewsSlot() {
    this.mobileTabBar.viewsSlot = null;
  }

  @action
  resizeTabs([entry]) {
    this.sizeTabs(entry.target);
  }

  // A tab and a half fills the row, so half of the next section stays in sight
  // and the fade is exactly that half. Both scale with the row, which keeps the
  // cue a consistent shape however wide it is: the icon sits in the middle of a
  // tab, so a fixed sliver would only ever show a tab's padding.
  @action
  sizeTabs(row) {
    const slot = Math.floor(
      row.clientWidth / (VISIBLE_TAB_SLOTS + PEEK_SLOT_RATIO)
    );

    if (slot !== this.tabSlot) {
      this.tabSlot = slot;
    }
  }

  // Brings the current section's tab into view when it's off the edge. Kept off
  // the resize path, so resizing the row doesn't also scroll it.
  @action
  revealActiveTab(row) {
    row.querySelector(".mobile-tab-bar__tab.--active")?.scrollIntoView({
      behavior: "instant",
      block: "nearest",
      inline: "nearest",
    });
  }

  <template>
    {{#if this.isVisible}}
      {{htmlClass "footer-nav-visible" "mobile-tab-bar-visible"}}
      {{#if this.mobileTabBar.isNestedPage}}
        {{htmlClass "mobile-tab-bar-nested"}}
      {{/if}}
      {{#if this.mobileTabBar.isTitledPage}}
        {{htmlClass "mobile-tab-bar-titled"}}
      {{/if}}
      {{#if this.viewsTucked}}
        {{htmlClass "mobile-tab-bar-views-tucked"}}
      {{/if}}

      {{#let this.mobileTabBar.barTabs as |tabs|}}
        {{#if this.topicControlsTucked}}
          {{htmlClass
            (if
              tabs.length
              "mobile-tab-bar-tucked"
              "mobile-tab-bar-actions-tucked"
            )
          }}
        {{/if}}
        <nav
          aria-label={{i18n "mobile_tab_bar.label"}}
          class={{dConcatClass
            "mobile-tab-bar"
            (unless tabs.length "--no-tabs")
            (if this.capabilities.isAppWebview "--with-hub")
            (if this.isTopic "--topic")
            (if this.viewsTucked "--views-tucked")
            (if
              this.topicControlsTucked
              (if tabs.length "--tucked" "--actions-tucked")
            )
          }}
        >
          {{#unless tabs.length}}
            <MenuButton />
          {{/unless}}
          <div
            class="mobile-tab-bar__views"
            {{didInsert this.registerViewsSlot}}
            {{willDestroy this.unregisterViewsSlot}}
          ></div>
          {{#if tabs.length}}
            <div class="mobile-tab-bar__controls">
              <MenuButton />
              <div
                class="mobile-tab-bar__tabs"
                style={{this.tabsStyle}}
                {{dScrollEdges}}
                {{didInsert this.sizeTabs this.revealActiveTab}}
                {{dOnResize this.resizeTabs}}
                {{didUpdate
                  this.revealActiveTab
                  this.mobileTabBar.sectionTabKey
                  tabs
                }}
              >
                <div class="mobile-tab-bar__track">
                  {{#each tabs key="key" as |tab|}}
                    <Tab @tab={{tab}} />
                  {{/each}}
                </div>
              </div>
              <CreateButton />
            </div>
          {{else}}
            <CreateButton />
          {{/if}}
          {{#if this.capabilities.isAppWebview}}
            <DButton
              class="btn-default mobile-tab-bar__hub"
              @action={{this.mobileTabBar.returnToHub}}
              @ariaLabel="mobile_tab_bar.hub"
              @icon="eject"
              @title="mobile_tab_bar.hub"
            />
          {{/if}}
        </nav>
      {{/let}}
    {{/if}}
  </template>
}
