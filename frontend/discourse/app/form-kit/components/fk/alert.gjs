import Component from "@glimmer/component";
import dIcon from "discourse/ui-kit/helpers/d-icon";

const DEFAULT_ICONS = {
  error: "circle-xmark",
  info: "circle-info",
  success: "circle-check",
  warning: "triangle-exclamation",
};

export default class FKAlert extends Component {
  get type() {
    return this.args.type || "info";
  }

  get icon() {
    return this.args.icon ?? DEFAULT_ICONS[this.type];
  }

  <template>
    <div class="form-kit__alert alert alert-{{this.type}}" ...attributes>
      {{#if this.icon}}
        {{dIcon this.icon}}
      {{/if}}

      <span class="form-kit__alert-message">{{yield}}</span>
    </div>
  </template>
}
