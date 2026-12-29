import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { sortOrders } from "../../../../../lib/select-fixtures.js";
import { SITE_DEFAULT } from "./held-mark-extension.js";

export default class HeldMarkSelectExample extends Component {
  @tracked value = SITE_DEFAULT;

  items = sortOrders();

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @identifier="sg-held-mark"
      @labelField="name"
      @onChange={{this.onChange}}
      @options={{this.items}}
      @value={{this.value}}
      @variant="button"
    />
  </template>
}
