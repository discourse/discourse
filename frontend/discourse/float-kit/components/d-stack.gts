import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { guidFor } from "@ember/object/internals";
import type { WithBoundArgs } from "@glint/template";
import { isDocumentRTL } from "discourse/lib/text-direction";
import TrackedMediaQuery from "discourse/lib/tracked-media-query";
import DSheet from "./d-sheet.ts";
import type Controller from "./d-sheet/controller.ts";
import type { PresentationArgs } from "./d-sheet/types.ts";

interface StackArgs {
  stackRoot: string;
  tracks: "right" | "bottom";
}

interface StackBlocks {
  default: [
    {
      Trigger: WithBoundArgs<typeof DSheet.Trigger, "sheet" | "forComponent">;
      Content: WithBoundArgs<typeof DStackContent, "sheet" | keyof StackArgs>;
      present: () => void;
      dismiss: () => void;
    },
  ];
}

class DStackContent extends Component<{
  Args: StackArgs & { sheet: Controller };
  Blocks: {
    default: [
      {
        sheet: Controller;
        Trigger: WithBoundArgs<typeof DSheet.Trigger, "sheet">;
        Stack: WithBoundArgs<typeof DStackNested, keyof StackArgs>;
        dismiss: () => void;
      },
    ];
  };
}> {
  @cached
  get stackingAnimation() {
    const horizontal = this.args.tracks === "right";
    const rtl = horizontal && isDocumentRTL();
    const origin = rtl ? "100% 50%" : "0 50%";
    return {
      [horizontal ? "translateX" : "translateY"]: ({
        progress,
      }: {
        progress: number;
      }) => {
        const offset = progress <= 1 ? -10 * progress : -12.5 + 2.5 * progress;
        return `${rtl ? -offset : offset}px`;
      },
      scale: [1, 0.933],
      transformOrigin: horizontal ? origin : "50% 0",
    };
  }

  <template>
    <DSheet.Portal>
      <DSheet.View
        class="d-stack__view"
        @contentPlacement={{@tracks}}
        @sheet={{@sheet}}
        @tracks={{@tracks}}
      >
        <DSheet.Backdrop
          class="d-stack__backdrop"
          @sheet={{@sheet}}
          @travelAnimation={{hash opacity=(array 0 0.4)}}
        />
        <DSheet.Content
          @sheet={{@sheet}}
          @stackingAnimation={{this.stackingAnimation}}
          as |ContentTag|
        >
          <ContentTag class="d-stack__content">
            <div class="d-stack__inner-content">
              {{yield
                (hash
                  sheet=@sheet
                  Trigger=(component DSheet.Trigger sheet=@sheet)
                  Stack=(component
                    DStackNested stackRoot=@stackRoot tracks=@tracks
                  )
                  dismiss=@sheet.requestDismiss
                )
              }}
            </div>
          </ContentTag>
        </DSheet.Content>
      </DSheet.View>
    </DSheet.Portal>
  </template>
}

class DStackNested extends Component<{ Args: StackArgs; Blocks: StackBlocks }> {
  get componentId() {
    return guidFor(this);
  }

  <template>
    <DSheet.Root
      @componentId={{this.componentId}}
      @forComponent={{@stackRoot}}
      @sheetRole="dialog"
      as |sheet|
    >
      {{yield
        (hash
          Trigger=(component
            DSheet.Trigger forComponent=this.componentId sheet=sheet
          )
          Content=(component
            DStackContent sheet=sheet stackRoot=@stackRoot tracks=@tracks
          )
          present=sheet.requestPresent
          dismiss=sheet.requestDismiss
        )
      }}
    </DSheet.Root>
  </template>
}

export default class DStack extends Component<{
  Element: HTMLDivElement;
  Args: PresentationArgs;
  Blocks: StackBlocks;
}> {
  largeViewport = new TrackedMediaQuery("(min-width: 700px)");

  willDestroy(...args: []) {
    super.willDestroy(...args);
    this.largeViewport.teardown();
  }

  get tracks(): StackArgs["tracks"] {
    return this.largeViewport.matches ? "right" : "bottom";
  }

  get componentId() {
    return this.args.componentId ?? guidFor(this);
  }

  <template>
    <DSheet.Stack.Root as |stack|>
      <DSheet.Root
        ...attributes
        @componentId={{this.componentId}}
        @defaultPresented={{@defaultPresented}}
        @forComponent={{stack.stackId}}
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
              DStackContent
              sheet=sheet
              stackRoot=stack.stackId
              tracks=this.tracks
            )
            present=sheet.requestPresent
            dismiss=sheet.requestDismiss
          )
        }}
      </DSheet.Root>
    </DSheet.Stack.Root>
  </template>
}
