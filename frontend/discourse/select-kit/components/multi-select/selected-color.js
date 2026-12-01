import { computed } from "@ember/object";
import { trustHTML } from "@ember/template";
import { classNames } from "@ember-decorators/component";
import deprecated from "discourse/lib/deprecated";
import SelectedNameComponent from "discourse/select-kit/components/selected-name";

@classNames("select-kit-selected-color")
export default class SelectedColor extends SelectedNameComponent {
  init() {
    super.init(...arguments);

    deprecated(
      "discourse/select-kit/components/multi-select/selected-color is deprecated and will be removed.",
      {
        id: "discourse.select-kit.unused-components",
        since: "2026.12.0",
      }
    );
  }

  @computed("name")
  get footerContent() {
    return trustHTML(
      `<span class="color-preview" style="background:#${this.name}"></span>`
    );
  }
}
