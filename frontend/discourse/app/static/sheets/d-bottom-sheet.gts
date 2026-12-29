import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import type { TemplateOnlyComponent } from "@ember/component/template-only";
import { action } from "@ember/object";
import { guidFor } from "@ember/object/internals";
import type { WithBoundArgs } from "@glint/template";
import DSheet, {
  type PresentationArgs,
  type SheetContent,
  type SheetController,
  type SheetControls,
} from "discourse/float-kit/components/d-sheet";
import concatClass from "discourse/ui-kit/helpers/d-concat-class";

const DETENTS = Object.freeze(["66vh"]);
const SCROLL_GESTURE_TRAP = Object.freeze({ yEnd: true });
const SCROLL_START_BEHAVIOR = Object.freeze({ dismissKeyboard: true });

const BottomSheetScrollArea: TemplateOnlyComponent<{
  Args: { sheet: SheetController; reachedLastDetent: boolean };
  Blocks: { default: [] };
}> = <template>
  <DSheet.Scroll.Root
    class="d-bottom-sheet__scroll-root bottom-sheet__scroll-root"
    as |controller|
  >
    <DSheet.Scroll.View
      class="d-bottom-sheet__scroll-view bottom-sheet__scroll-view"
      @controller={{controller}}
      @onScrollStart={{SCROLL_START_BEHAVIOR}}
      @safeArea="layout-viewport"
      @scrollGesture={{if @reachedLastDetent "auto" false}}
      @scrollGestureTrap={{SCROLL_GESTURE_TRAP}}
      @sheet={{@sheet}}
    >
      <DSheet.Scroll.Content
        class="d-bottom-sheet__scroll-content bottom-sheet__scroll-content"
        @controller={{controller}}
      >
        {{yield}}
      </DSheet.Scroll.Content>
    </DSheet.Scroll.View>
  </DSheet.Scroll.Root>
</template>;

class ExpandableView extends Component<{
  Element: HTMLDivElement;
  Args: { sheet: SheetController };
  Blocks: { default: [boolean] };
}> {
  @tracked isExpanded = false;

  get travelHandler() {
    return this.isExpanded ? this.handleTravel : undefined;
  }

  @action
  handleTravel(event: { progress: number }) {
    if (event.progress < 0.999) {
      this.args.sheet.view?.focus();
    }
  }

  @action
  handleTravelRangeChange({ start, end }: { start: number; end: number }) {
    // On iOS the next swipe can start while the sheet is still bouncing.
    if (this.args.sheet.isOpen && start === 2 && end === 2) {
      this.isExpanded = true;
    }
  }

  <template>
    <DSheet.View
      class="d-bottom-sheet__view bottom-sheet__view --expandable"
      ...attributes
      @detents={{unless this.isExpanded DETENTS}}
      @onTravel={{this.travelHandler}}
      @onTravelRangeChange={{this.handleTravelRangeChange}}
      @sheet={{@sheet}}
      @swipeOvershoot={{false}}
    >
      {{yield this.isExpanded}}
    </DSheet.View>
  </template>
}

const BottomSheetInnerContent: TemplateOnlyComponent<{
  Args: {
    sheet: SheetController;
    expandable: boolean;
    handleAction: "step" | "dismiss";
  };
  Blocks: { default: [] };
}> = <template>
  <DSheet.Backdrop @sheet={{@sheet}} @themeColorDimming="auto" />
  <DSheet.Content @sheet={{@sheet}} as |ContentTag|>
    <ContentTag
      class={{concatClass
        "d-bottom-sheet__content bottom-sheet__content"
        (if @expandable "--expandable")
      }}
    >
      <DSheet.BleedingBackground
        class="d-bottom-sheet__bleeding-background bottom-sheet__bleeding-background"
        @sheet={{@sheet}}
      />
      <DSheet.Handle
        class="d-bottom-sheet__handle bottom-sheet__handle"
        @action={{@handleAction}}
        @sheet={{@sheet}}
      />
      {{yield}}
    </ContentTag>
  </DSheet.Content>
</template>;

const BottomSheetContent: TemplateOnlyComponent<{
  Element: HTMLDivElement;
  Args: { sheet: SheetController; expandable?: boolean };
  Blocks: {
    /** Render a Title or set aria-label on Content to name the dialog. */
    default: [
      /** Components and actions for this dialog. */
      content: SheetContent & {
        /** Scrollable region that hands vertical gestures back to the sheet. */
        ScrollArea: WithBoundArgs<
          typeof BottomSheetScrollArea,
          "sheet" | "reachedLastDetent"
        >;
        /** Expand to full height when `@expandable` is enabled. */
        expand?: () => void;
        /** Whether the expandable sheet has reached full height. */
        isExpanded?: boolean;
      },
    ];
  };
}> = <template>
  <DSheet.Portal
    @sheet={{@sheet}}
    @shouldRenderView={{@sheet.shouldRenderView}}
  >
    {{#if @expandable}}
      <ExpandableView ...attributes @sheet={{@sheet}} as |isExpanded|>
        <BottomSheetInnerContent
          @expandable={{true}}
          @handleAction={{if isExpanded "dismiss" "step"}}
          @sheet={{@sheet}}
        >
          {{yield
            (hash
              ScrollArea=(component
                BottomSheetScrollArea reachedLastDetent=isExpanded sheet=@sheet
              )
              Title=(component DSheet.Title sheet=@sheet)
              Description=(component DSheet.Description sheet=@sheet)
              Trigger=(component DSheet.Trigger sheet=@sheet)
              expand=(fn @sheet.stepToDetent 2)
              isExpanded=isExpanded
              dismiss=@sheet.requestDismiss
            )
          }}
        </BottomSheetInnerContent>
      </ExpandableView>
    {{else}}
      <DSheet.View
        class="d-bottom-sheet__view bottom-sheet__view"
        ...attributes
        @sheet={{@sheet}}
      >
        <BottomSheetInnerContent
          @expandable={{false}}
          @handleAction="dismiss"
          @sheet={{@sheet}}
        >
          {{yield
            (hash
              ScrollArea=(component
                BottomSheetScrollArea reachedLastDetent=true sheet=@sheet
              )
              Title=(component DSheet.Title sheet=@sheet)
              Description=(component DSheet.Description sheet=@sheet)
              Trigger=(component DSheet.Trigger sheet=@sheet)
              dismiss=@sheet.requestDismiss
            )
          }}
        </BottomSheetInnerContent>
      </DSheet.View>
    {{/if}}
  </DSheet.Portal>
</template>;

export interface Signature {
  Element: HTMLDivElement;
  Args: PresentationArgs & {
    /** Open at partial height and let the user expand to the full height. */
    expandable?: boolean;
  };
  Blocks: {
    /** Render the trigger and the dialog together. */
    default: [
      /** Components and actions bound to this sheet. */
      controls: SheetControls<
        WithBoundArgs<typeof BottomSheetContent, "sheet" | "expandable">
      >,
    ];
  };
}

/** A bottom-aligned sheet with an optional intermediate stop. */
export default class DBottomSheet extends Component<Signature> {
  get componentId() {
    return this.args.componentId ?? guidFor(this);
  }

  <template>
    <DSheet.Root
      class="d-bottom-sheet bottom-sheet"
      ...attributes
      @componentId={{this.componentId}}
      @defaultPresented={{@defaultPresented}}
      @onClosed={{@onClosed}}
      @onPresentedChange={{@onPresentedChange}}
      @presented={{@presented}}
      @sheetRole="dialog"
      as |sheet|
    >
      {{yield
        (hash
          Trigger=(component
            DSheet.Trigger forComponent=this.componentId sheet=sheet
          )
          Content=(component
            BottomSheetContent sheet=sheet expandable=@expandable
          )
          present=sheet.requestPresent
          dismiss=sheet.requestDismiss
        )
      }}
    </DSheet.Root>
  </template>
}
