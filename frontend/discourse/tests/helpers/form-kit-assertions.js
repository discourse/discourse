import { capitalize } from "@ember/string";
import { isBlank } from "@ember/utils";
import QUnit from "qunit";
import { codeEditorValue } from "discourse/tests/helpers/code-editor-helper";
import { query } from "discourse/tests/helpers/qunit-helpers";
import DSelectDOM from "discourse/tests/helpers/ui-kit/select/d-select-dom";

class FieldsetHelper {
  constructor(element, context, name) {
    this.element = element;
    this.name = name;
    this.context = context;
  }

  hasTitle(title, message) {
    this.context
      .dom(this.element.querySelector(".form-kit__fieldset-title"))
      .hasText(title, message);
  }

  hasDescription(description, message) {
    this.context
      .dom(this.element.querySelector(".form-kit__fieldset-description"))
      .hasText(description, message);
  }

  includesText(content, message) {
    this.context.dom(this.element).includesText(content, message);
  }

  doesNotExist(message) {
    this.context.dom(this.element).doesNotExist(message);
  }

  exists(message) {
    this.context.dom(this.element).exists(message);
  }
}

class FieldHelper {
  constructor(element, context, name) {
    this.element = element;
    this.name = name;
    this.context = context;
  }

  get dSelectElement() {
    return this.element.querySelector(
      ".form-kit__control-custom .d-select, .form-kit__control-select.d-select"
    );
  }

  get resolvedControlType() {
    const type = this.element.dataset.controlType;

    if (type !== "custom" && type !== "select") {
      return type;
    }

    // A select field renders a DSelect, a select-kit multi-select or a native select.
    if (this.dSelectElement) {
      return this.dSelectElement.classList.contains("--multiple")
        ? "d-select-multiple"
        : "d-select";
    }

    if (
      this.element.querySelector(
        ".form-kit__control-custom .multi-select, .form-kit__control-select.multi-select"
      )
    ) {
      return "multi-select";
    }

    if (type === "select") {
      return type;
    }

    if (
      this.element.querySelector(
        ".form-kit__control-custom .tag-chooser, .form-kit__control-custom .tag-group-chooser, .form-kit__control-tag-chooser"
      )
    ) {
      return "tag-chooser";
    }

    return type;
  }

  get value() {
    this.context.dom(this.element).exists(`field '${this.name}' exists`);

    switch (this.resolvedControlType) {
      case "d-select":
      case "d-select-multiple": {
        return new DSelectDOM(this.dSelectElement).root.dataset.value;
      }
      case "multi-select": {
        return this.element.querySelector(".select-kit-header")?.dataset?.value;
      }
      case "image": {
        return this.element
          .querySelector(".form-kit__control-image a.lightbox")
          ?.getAttribute("href");
      }
      case "radio-group": {
        return this.element.querySelector(".form-kit__control-radio:checked")
          ?.value;
      }
      case "password":
        return this.element.querySelector(".form-kit__control-password").value;
      case "input":
      case "input-number":
      case "input-text":
      case "input-date":
      case "input-email":
        return this.element.querySelector(".form-kit__control-input").value;
      case "icon":
        return (
          this.element.querySelector(".d-icon-grid-picker")?.dataset?.value ||
          undefined
        );
      case "question": {
        return (
          this.element.querySelector(".form-kit__control-radio:checked")
            ?.value === "true"
        );
      }
      case "toggle": {
        return (
          this.element
            .querySelector(".form-kit__control-toggle")
            .getAttribute("aria-checked") === "true"
        );
      }
      case "textarea": {
        return this.element.querySelector(".form-kit__control-textarea").value;
      }
      case "code": {
        return codeEditorValue(
          this.element.querySelector(".form-kit__control-code")
        );
      }
      case "composer": {
        return this.element.querySelector(
          ".form-kit__control-composer .d-editor-input"
        ).value;
      }
      case "select": {
        return this.element.querySelector("select.form-kit__control-select")
          .value;
      }
      case "color": {
        return this.element.querySelector(".form-kit__control-color-input-hex")
          .value;
      }
      case "menu": {
        return this.element.querySelector(".form-kit__control-menu-trigger")
          .dataset.value;
      }
      case "checkbox": {
        return this.element.querySelector(".form-kit__control-checkbox")
          .checked;
      }
      case "calendar": {
        throw new Error(
          `Calendar is a complex type, value can't be check from UI components`
        );
      }
      case "category-chooser":
      case "tag-chooser": {
        const select = this.element.querySelector(
          ".form-kit__control-tag-chooser.d-select, .form-kit__control-category-chooser.d-select"
        );
        return select
          ? select.dataset.value
          : this.element.querySelector(".select-kit-header")?.dataset?.value;
      }
    }
  }

  get disabled() {
    this.context.dom(this.element).exists();
    return this.element.dataset.disabled === "";
  }

  isEnabled(message) {
    this.context.notOk(this.disabled, message);
  }

  hasValue(value, message) {
    this.context.deepEqual(this.value, value, message);
  }

  hasNoValue(message) {
    this.context.true(isBlank(this.value), message);
  }

  isDisabled(message) {
    this.context.ok(this.disabled, message);
  }

  hasTitle(title, message) {
    switch (this.element.dataset.controlType) {
      case "checkbox": {
        this.context
          .dom(this.element.querySelector(".form-kit__control-checkbox-title"))
          .hasText(title, message);
        break;
      }
      default: {
        this.context
          .dom(this.element.querySelector(".form-kit__container-title"))
          .hasText(title, message);
      }
    }
  }

  hasDescription(description, message) {
    switch (this.element.dataset.controlType) {
      case "checkbox": {
        this.context
          .dom(
            this.element.querySelector(
              ".form-kit__control-checkbox-description"
            )
          )
          .hasText(description, message);
        break;
      }
      default: {
        this.context
          .dom(this.element.querySelector(".form-kit__container-description"))
          .hasText(description, message);
      }
    }
  }

  hasCharCounter(current, max, message) {
    this.context
      .dom(this.element.querySelector(".form-kit__char-counter"))
      .includesText(`${current}/${max}`, message);
  }

  hasError(error, message) {
    this.context
      .dom(this.element.querySelector(".form-kit__errors"))
      .includesText(error, message);
  }

  hasNoErrors(message) {
    this.context
      .dom(this.element.querySelector(".form-kit__errors"))
      .doesNotExist(message);
  }

  doesNotExist(message) {
    this.context.dom(this.element).doesNotExist(message);
  }

  exists(message) {
    this.context.dom(this.element).exists(message);
  }
}

class FormHelper {
  constructor(selector, context) {
    this.context = context;
    if (selector instanceof HTMLElement) {
      this.element = selector;
    } else {
      this.element = query(selector);
    }
  }

  hasErrors(fields, assertionMessage) {
    const messages = Object.keys(fields).map((name) => {
      return `${capitalize(name)}: ${fields[name]}`;
    });

    this.context
      .dom(this.element.querySelector(".form-kit__errors-summary-list"))
      .hasText(messages.join(" "), assertionMessage);
  }

  hasNoErrors(message) {
    this.context
      .dom(this.element.querySelector(".form-kit__errors-summary-list"))
      .doesNotExist(message);
  }

  field(name) {
    return new FieldHelper(
      query(`.form-kit__field[data-name="${name}"]`, this.element),
      this.context,
      name
    );
  }

  fieldset(name) {
    return new FieldsetHelper(
      query(`.form-kit__fieldset[name="${name}"]`, this.element),
      this.context,
      name
    );
  }
}

export function setupFormKitAssertions() {
  QUnit.assert.form = function (selector = "form") {
    return new FormHelper(selector, this);
  };
}
