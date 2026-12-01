import { schedule } from "@ember/runloop";
import { classNames } from "@ember-decorators/component";
import deprecated from "discourse/lib/deprecated";
import { escapeExpression } from "discourse/lib/utilities";
import SelectedNameComponent from "discourse/select-kit/components/selected-name";

@classNames("select-kit-selected-color")
export default class SelectedColor extends SelectedNameComponent {
  init() {
    super.init(...arguments);

    deprecated(
      "discourse/select-kit/components/selected-color is deprecated and will be removed.",
      {
        id: "discourse.select-kit.unused-components",
        since: "2026.12.0",
      }
    );
  }

  didInsertElement() {
    super.didInsertElement(...arguments);

    schedule("afterRender", () => {
      const element = document.querySelector(
        `#${this.selectKit.uniqueID} #${this.id}`
      );

      if (!element) {
        return;
      }

      element.style.borderBottom = "2px solid transparent";
      const color = escapeExpression(this.name);
      element.style.borderBottomColor = `#${color}`;
    });
  }
}
