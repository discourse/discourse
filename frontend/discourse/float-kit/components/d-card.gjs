import Component from "@glimmer/component";
import { guidFor } from "@ember/object/internals";
import DSheet from "./d-sheet.js";

const ENTERING_ANIMATION_SETTINGS = Object.freeze({
  easing: "spring",
  stiffness: 260,
  damping: 20,
  mass: 1,
});
const BACKDROP_TRAVEL_ANIMATION = Object.freeze({
  opacity: ({ progress }) => Math.min(0.4 * progress, 0.4),
});
const CONTENT_TRAVEL_ANIMATION = Object.freeze({
  scale: Object.freeze([0.8, 1]),
});
const DCardContent = <template>
  <DSheet.Portal @sheet={{@sheet}}>
    <DSheet.View
      class="d-card"
      @bottomColorHint={{false}}
      @contentPlacement="center"
      @enteringAnimationSettings={{ENTERING_ANIMATION_SETTINGS}}
      @sheet={{@sheet}}
      @tracks="top"
    >
      <DSheet.Backdrop
        @sheet={{@sheet}}
        @themeColorDimming="auto"
        @travelAnimation={{BACKDROP_TRAVEL_ANIMATION}}
      />
      <DSheet.Content
        @sheet={{@sheet}}
        @travelAnimation={{CONTENT_TRAVEL_ANIMATION}}
        as |ContentTag|
      >
        <ContentTag class="d-card-content">
          {{yield
            (hash
              Trigger=(component DSheet.Trigger sheet=@sheet)
              dismiss=@sheet.requestDismiss
            )
          }}
        </ContentTag>
      </DSheet.Content>
    </DSheet.View>
  </DSheet.Portal>
</template>;

export default class DCard extends Component {
  get componentId() {
    return this.args.componentId ?? guidFor(this);
  }

  <template>
    <DSheet.Root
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
          Content=(component DCardContent sheet=sheet)
          present=sheet.requestPresent
          dismiss=sheet.requestDismiss
        )
      }}
    </DSheet.Root>
  </template>
}
