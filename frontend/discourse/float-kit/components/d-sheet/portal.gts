import Component from "@glimmer/component";
import type Controller from "./controller.ts";

export default class Portal extends Component<{
  Args: {
    /** Element that receives the portal. Defaults to the page body. */
    container?: Element | null;
    /** Whether to render the block in its destination. */
    shouldRenderView?: boolean;
    /** Optional controller passed through by sheet presets. */
    sheet?: Controller;
  };
  Blocks: { default: [] };
}> {
  get element() {
    return (
      this.args.container ??
      document.getElementById("ember-testing") ??
      document.body
    );
  }

  get shouldRender() {
    return this.args.shouldRenderView ?? true;
  }

  <template>
    {{#in-element this.element insertBefore=null}}
      {{#if this.shouldRender}}
        {{yield}}
      {{/if}}
    {{/in-element}}
  </template>
}
