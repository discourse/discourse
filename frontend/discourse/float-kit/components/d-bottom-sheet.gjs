import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { guidFor } from "@ember/object/internals";
import DSheet from "discourse/float-kit/components/d-sheet";
import concatClass from "discourse/ui-kit/helpers/d-concat-class";

const DETENTS = Object.freeze(["66vh"]);
const SCROLL_GESTURE_TRAP = Object.freeze({ yEnd: true });
const SCROLL_START_BEHAVIOR = Object.freeze({ dismissKeyboard: true });

const BottomSheetScrollArea = <template>
  <DSheet.Scroll.Root class="bottom-sheet__scroll-root" as |controller|>
    <DSheet.Scroll.View
      class="bottom-sheet__scroll-view"
      @controller={{controller}}
      @onScrollStart={{SCROLL_START_BEHAVIOR}}
      @safeArea="layout-viewport"
      @scrollGesture={{if @reachedLastDetent "auto" false}}
      @scrollGestureTrap={{SCROLL_GESTURE_TRAP}}
      @sheet={{@sheet}}
    >
      <DSheet.Scroll.Content
        class="bottom-sheet__scroll-content"
        @controller={{controller}}
      >
        {{yield}}
      </DSheet.Scroll.Content>
    </DSheet.Scroll.View>
  </DSheet.Scroll.Root>
</template>;

class ExpandableView extends Component {
  get travelHandler() {
    return this.args.reachedLastDetent ? this.handleTravel : undefined;
  }

  @action
  handleTravel(event) {
    if (event.progress < 0.999) {
      this.args.sheet.view?.focus();
    }
  }

  @action
  handleTravelEnd() {
    const { sheet } = this.args;
    if (sheet.state.openness.isClosed || sheet.activeDetent === 0) {
      this.args.setReachedLastDetent(false);
    } else if (sheet.activeDetent === 2) {
      this.args.setReachedLastDetent(true);
    }
  }

  <template>
    <DSheet.View
      class="bottom-sheet__view --expandable"
      @detents={{unless @reachedLastDetent DETENTS}}
      @onTravel={{this.travelHandler}}
      @onTravelEnd={{this.handleTravelEnd}}
      @sheet={{@sheet}}
      @swipeOvershoot={{false}}
    >
      {{yield}}
    </DSheet.View>
  </template>
}

const BottomSheetInnerContent = <template>
  <DSheet.Backdrop @sheet={{@sheet}} @themeColorDimming="auto" />
  <DSheet.Content @sheet={{@sheet}} as |ContentTag|>
    <ContentTag
      class={{concatClass
        "bottom-sheet__content"
        (if @expandable "--expandable")
      }}
    >
      <DSheet.BleedingBackground
        class="bottom-sheet__bleeding-background"
        @sheet={{@sheet}}
      />
      <DSheet.Handle
        class="bottom-sheet__handle"
        @action={{@handleAction}}
        @sheet={{@sheet}}
      />
      {{yield}}
    </ContentTag>
  </DSheet.Content>
</template>;

const BottomSheetContent = <template>
  <DSheet.Portal @sheet={{@sheet}}>
    {{#if @expandable}}
      <ExpandableView
        @reachedLastDetent={{@reachedLastDetent}}
        @setReachedLastDetent={{@setReachedLastDetent}}
        @sheet={{@sheet}}
      >
        <BottomSheetInnerContent
          @expandable={{true}}
          @handleAction={{if @reachedLastDetent "dismiss" "step"}}
          @sheet={{@sheet}}
        >
          {{yield
            (hash
              ScrollArea=(component
                BottomSheetScrollArea
                reachedLastDetent=@reachedLastDetent
                sheet=@sheet
              )
              Trigger=(component DSheet.Trigger sheet=@sheet)
              expand=(fn @sheet.stepToDetent 2)
              isExpanded=@reachedLastDetent
              dismiss=@sheet.requestDismiss
            )
          }}
        </BottomSheetInnerContent>
      </ExpandableView>
    {{else}}
      <DSheet.View class="bottom-sheet__view" @sheet={{@sheet}}>
        <BottomSheetInnerContent
          @expandable={{false}}
          @handleAction="dismiss"
          @sheet={{@sheet}}
        >
          {{yield
            (hash
              ScrollArea=(component
                BottomSheetScrollArea reachedLastDetent=false sheet=@sheet
              )
              Trigger=(component DSheet.Trigger sheet=@sheet)
              dismiss=@sheet.requestDismiss
            )
          }}
        </BottomSheetInnerContent>
      </DSheet.View>
    {{/if}}
  </DSheet.Portal>
</template>;

export default class DBottomSheet extends Component {
  @tracked reachedLastDetent = false;

  get componentId() {
    return this.args.componentId ?? guidFor(this);
  }

  @action
  setReachedLastDetent(value) {
    this.reachedLastDetent = value;
  }

  <template>
    <DSheet.Root
      class="bottom-sheet"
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
            BottomSheetContent
            sheet=sheet
            expandable=@expandable
            reachedLastDetent=this.reachedLastDetent
            setReachedLastDetent=this.setReachedLastDetent
          )
          present=sheet.requestPresent
          dismiss=sheet.requestDismiss
        )
      }}
    </DSheet.Root>
  </template>
}
