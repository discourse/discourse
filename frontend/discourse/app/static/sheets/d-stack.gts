import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { guidFor } from "@ember/object/internals";
import type { WithBoundArgs } from "@glint/template";
import DSheet, {
  type PresentationArgs,
  type SheetContent,
  type SheetController,
  type SheetControls,
} from "discourse/float-kit/components/d-sheet";
import { isDocumentRTL } from "discourse/lib/text-direction";
import TrackedMediaQuery from "discourse/lib/tracked-media-query";

interface StackArgs {
  stackRoot: string;
  tracks: "right" | "bottom";
}

interface StackBlocks {
  /** Render the trigger and the dialog together. */
  default: [
    /** Components and actions bound to this sheet. */
    controls: SheetControls<
      WithBoundArgs<typeof DStackContent, "sheet" | keyof StackArgs>
    >,
  ];
}

class DStackContent extends Component<{
  Element: HTMLDivElement;
  Args: StackArgs & { sheet: SheetController };
  Blocks: {
    /** Render a Title or set aria-label on Content to name the dialog. */
    default: [
      /** Components and actions for this dialog. */
      content: SheetContent & {
        /** Controller for custom sheet outlets. */
        sheet: SheetController;
        /** Child dialog that shares the parent stack and placement. */
        Stack: WithBoundArgs<typeof DStackNested, keyof StackArgs>;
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
        ...attributes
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
                  Title=(component DSheet.Title sheet=@sheet)
                  Description=(component DSheet.Description sheet=@sheet)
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

class DStackNested extends Component<{
  Element: HTMLDivElement;
  Args: StackArgs;
  Blocks: StackBlocks;
}> {
  get componentId() {
    return guidFor(this);
  }

  <template>
    <DSheet.Root
      class="d-stack"
      ...attributes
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

export interface Signature {
  Element: HTMLDivElement;
  Args: PresentationArgs;
  Blocks: StackBlocks;
}

/** Nested dialogs that slide from the bottom on narrow screens and the inline end on wider screens. */
export default class DStack extends Component<Signature> {
  #largeViewport = new TrackedMediaQuery("(min-width: 700px)");

  willDestroy(...args: []) {
    super.willDestroy(...args);
    this.#largeViewport.teardown();
  }

  get tracks(): StackArgs["tracks"] {
    return this.#largeViewport.matches ? "right" : "bottom";
  }

  get componentId() {
    return this.args.componentId ?? guidFor(this);
  }

  <template>
    <DSheet.Stack.Root as |stack|>
      <DSheet.Root
        class="d-stack"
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
