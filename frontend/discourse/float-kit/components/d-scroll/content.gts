import Component from "@glimmer/component";
import { modifier } from "ember-modifier";
import mergeScrollAttributes from "../../modifiers/merge-scroll-attributes.ts";
import type ScrollController from "./controller.ts";
import nativeFocusScrollPrevention from "./native-focus-scroll-prevention.ts";

const registerContent = modifier(
  (element: HTMLElement, [controller]: [ScrollController]) => {
    controller.registerContent(element);

    return () => controller.unregisterContent(element);
  }
);

const registerSpacer = modifier(
  (
    element: HTMLElement,
    [register]: [ScrollController["registerStartSpacer"]]
  ) => {
    register(element);
    return () => register(null);
  }
);

function parentElement(element: Element) {
  return element.parentElement;
}

export default class DScrollContent extends Component<{
  Element: HTMLDivElement;
  Args: { controller: ScrollController };
  Blocks: { default: [] };
}> {
  get view() {
    return this.args.controller.viewOwner!;
  }

  <template>
    <div
      data-d-scroll={{this.view.scrollContainerDataAttribute}}
      role={{this.view.computedRole}}
      style={{this.view.combinedStyle}}
      tabindex={{this.view.computedTabIndex}}
      {{this.view.syncScrollTrapState
        @controller
        this.view.scrollTrapX
        this.view.scrollTrapY
      }}
      {{this.view.registerElement @controller}}
      {{on "scroll" this.view.onScrollEvent passive=true}}
      {{on "scrollend" this.view.handleScrollEnd}}
      {{on "focusin" this.view.onFocusInsideEvent capture=true}}
      {{on "focusout" this.view.onBlurInsideEvent capture=true}}
      {{this.view.manageGestureTrap
        this.view.axis
        this.view.scrollGestureTrap
        this.view.pageScroll
      }}
      {{this.view.manageSafeArea
        this.view.axis
        this.view.safeArea
        this.view.sheet
      }}
      {{nativeFocusScrollPrevention this.view.shouldPreventNativeFocus}}
    >
      {{#if this.view.needsSwipeTrapObserver}}
        <div
          data-d-scroll={{this.view.startSpyDataScroll}}
          {{this.view.registerStartSpy}}
        ></div>
      {{/if}}
      {{#if this.view.shouldRenderSpacers}}
        <div
          data-d-scroll={{this.view.startSpacerDataScroll}}
          style="height: 0px;"
          {{registerSpacer @controller.registerStartSpacer}}
        ></div>
      {{/if}}
      <div
        ...attributes
        {{registerContent @controller}}
        {{mergeScrollAttributes
          "content"
          (if @controller.overflowX "overflow-x" "no-overflow-x")
          (if @controller.overflowY "overflow-y" "no-overflow-y")
          (if @controller.scrollTrapX "trap-x")
          (if @controller.scrollTrapY "trap-y")
          mirrorTargetTokens=this.view.scrollContainerDataAttribute
          mirrorTo=parentElement
        }}
      >
        {{yield}}
      </div>
      {{#if this.view.shouldRenderSpacers}}
        <div
          data-d-scroll={{this.view.endSpacerDataScroll}}
          style="height: 0px;"
          {{registerSpacer @controller.registerEndSpacer}}
        ></div>
      {{/if}}
      {{#if this.view.needsSwipeTrapObserver}}
        <div
          data-d-scroll={{this.view.endSpyDataScroll}}
          {{this.view.registerEndSpy}}
        ></div>
      {{/if}}
    </div>
  </template>
}
