import Component from "@glimmer/component";
import { registerDestructor } from "@ember/destroyable";
import type Owner from "@ember/owner";
import mergeScrollAttributes from "../../modifiers/merge-scroll-attributes.ts";
import ScrollController from "./controller.ts";

export default class DScrollRoot extends Component<{
  Element: HTMLDivElement;
  Blocks: { default: [ScrollController] };
}> {
  controller = new ScrollController();

  constructor(...args: [owner: Owner, args: object]) {
    super(...args);

    registerDestructor(this, () => {
      this.controller.cleanup();
    });
  }

  <template>
    <div ...attributes {{mergeScrollAttributes "root"}}>
      {{yield this.controller}}
    </div>
  </template>
}
