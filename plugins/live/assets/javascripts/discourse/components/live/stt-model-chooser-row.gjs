import { classNames } from "@ember-decorators/component";
import SelectKitRowComponent from "discourse/select-kit/components/select-kit/select-kit-row";

@classNames("live-stt-model-chooser-row")
export default class SttModelChooserRow extends SelectKitRowComponent {
  <template>
    <div class="texts">
      <span class="name">{{this.label}}</span>
      {{#if this.item.description}}
        <span class="desc">{{this.item.description}}</span>
      {{/if}}
    </div>
  </template>
}
