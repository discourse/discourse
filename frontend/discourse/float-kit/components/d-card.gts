import Component from "@glimmer/component";
import type { TemplateOnlyComponent } from "@ember/component/template-only";
import { guidFor } from "@ember/object/internals";
import type { WithBoundArgs } from "@glint/template";
import DSheet from "./d-sheet.ts";
import type Controller from "./d-sheet/controller.js";
import type { PresentationArgs } from "./d-sheet/types.ts";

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
  Args: { sheet: Controller };
  Blocks: {
    default: [
      {
        Trigger: WithBoundArgs<typeof DSheet.Trigger, "sheet">;
        dismiss: () => void;
      },
    ];
  };
}> = <template>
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

export default class DCard extends Component<{
  Element: HTMLDivElement;
  Args: PresentationArgs;
  Blocks: {
    default: [
      {
        Trigger: WithBoundArgs<typeof DSheet.Trigger, "sheet" | "forComponent">;
        Content: WithBoundArgs<typeof DCardContent, "sheet">;
        present: () => void;
        dismiss: () => void;
      },
    ];
  };
}> {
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
