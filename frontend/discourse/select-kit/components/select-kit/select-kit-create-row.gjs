import { classNames } from "@ember-decorators/component";
import deprecated from "discourse/lib/deprecated";
import SelectKitRowComponent from "discourse/select-kit/components/select-kit/select-kit-row";
import dIcon from "discourse/ui-kit/helpers/d-icon";

@classNames("create")
export default class SelectKitCreateRow extends SelectKitRowComponent {
  init() {
    super.init(...arguments);

    deprecated(
      "discourse/select-kit/components/select-kit/select-kit-create-row is deprecated and will be removed.",
      {
        id: "discourse.select-kit.unused-components",
        since: "2026.12.0",
      }
    );
  }

  <template>
    {{#each this.icons as |i|}}
      {{dIcon i translatedTitle=this.dasherizedTitle}}
    {{/each}}

    <span class="name">
      {{this.label}}
    </span>
  </template>
}
