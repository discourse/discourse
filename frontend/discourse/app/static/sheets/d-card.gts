import Component from "@glimmer/component";
import type { TemplateOnlyComponent } from "@ember/component/template-only";
import { guidFor } from "@ember/object/internals";
import type { WithBoundArgs } from "@glint/template";
import DSheet, {
  type PresentationArgs,
  type SheetContent,
  type SheetController,
  type SheetControls,
} from "discourse/float-kit/components/d-sheet";

const ENTERING_ANIMATION_SETTINGS = Object.freeze({
  easing: "spring",
  stiffness: 260,
  damping: 20,
  mass: 1,
});
const BACKDROP_TRAVEL_ANIMATION = Object.freeze({
  opacity: ({ progress }: { progress: number }) =>
    Math.min(0.4 * progress, 0.4),
});
const CONTENT_TRAVEL_ANIMATION = Object.freeze({
  scale: Object.freeze([0.8, 1]),
});
const DCardContent: TemplateOnlyComponent<{
  Element: HTMLDivElement;
  Args: { sheet: SheetController };
  Blocks: {
    /** Render a Title or set aria-label on Content to name the dialog. */
    default: [
      /** Components and actions for this dialog. */
      content: SheetContent,
    ];
  };
}> = <template>
  <DSheet.Portal @sheet={{@sheet}}>
    <DSheet.View
      class="d-card"
      ...attributes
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
        <ContentTag class="d-card__content d-card-content">
          {{yield
            (hash
              Title=(component DSheet.Title sheet=@sheet)
              Description=(component DSheet.Description sheet=@sheet)
              Trigger=(component DSheet.Trigger sheet=@sheet)
              dismiss=@sheet.requestDismiss
            )
          }}
        </ContentTag>
      </DSheet.Content>
    </DSheet.View>
  </DSheet.Portal>
</template>;

export interface Signature {
  Element: HTMLDivElement;
  Args: PresentationArgs;
  Blocks: {
    /** Render the trigger and the dialog together. */
    default: [
      /** Components and actions bound to this sheet. */
      controls: SheetControls<WithBoundArgs<typeof DCardContent, "sheet">>,
    ];
  };
}

/** A centered dialog for a short task, dismissible by swiping upward. */
export default class DCard extends Component<Signature> {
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
