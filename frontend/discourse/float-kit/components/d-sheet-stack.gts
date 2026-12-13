import Component from "@glimmer/component";
import { registerDestructor } from "@ember/destroyable";
import { guidFor } from "@ember/object/internals";
import type Owner from "@ember/owner";
import { service } from "@ember/service";
import type { WithBoundArgs } from "@glint/template";
import type SheetStackRegistry from "discourse/float-kit/services/sheet-stack-registry";
import mergeSheetStackAttributes from "../modifiers/merge-sheet-stack-attributes.ts";
import StackOutlet from "./d-sheet-stack-outlet.gts";

interface StackSignature {
  Element: HTMLDivElement;
  Args: {
    /** Identifier used by sheets joining this stack. */
    componentId?: string;
  };
  Blocks: {
    default: [
      {
        stackId: string;
        Outlet: WithBoundArgs<typeof StackOutlet, "stackId">;
      },
    ];
  };
}

export default class Root extends Component<StackSignature> {
  @service declare sheetStackRegistry: SheetStackRegistry;

  id = this.args.componentId || guidFor(this);

  constructor(owner: Owner, args: StackSignature["Args"]) {
    super(owner, args);

    this.sheetStackRegistry.registerStack({ id: this.id });

    registerDestructor(this, () => {
      this.sheetStackRegistry.unregisterStack(this.id);
    });
  }

  <template>
    <div ...attributes {{mergeSheetStackAttributes "root"}}>
      {{yield
        (hash stackId=this.id Outlet=(component StackOutlet stackId=this.id))
      }}
    </div>
  </template>
}
