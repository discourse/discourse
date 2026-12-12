import { click, fillIn, triggerEvent, waitFor } from "@ember/test-helpers";
import {
  codeEditorValue,
  fillInCodeEditor,
} from "discourse/tests/helpers/code-editor-helper";
import { query } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import DSelectDOM from "discourse/tests/helpers/ui-kit/select/d-select-dom";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { NO_VALUE_OPTION } from "discourse/ui-kit/d-native-select";

class Field {
  constructor(selector) {
    if (selector instanceof HTMLElement) {
      this.element = selector;
    } else {
      this.element = query(selector);
    }
  }

  get controlType() {
    return this.element.dataset.controlType;
  }

  get resolvedControlType() {
    const type = this.controlType;

    if (this.dSelectElement?.matches(".form-kit__control-tag-chooser")) {
      return "tag-chooser";
    }

    // A select field renders a DSelect, a select-kit multi-select or a native select.
    if (type === "select" || type === "custom") {
      if (this.dSelectElement) {
        return this.dSelectElement.classList.contains("--multiple")
          ? "d-select-multiple"
          : "d-select";
      }

      if (this.multiSelectElement) {
        return "multi-select";
      }
    }

    if (type && type !== "custom") {
      return type;
    }

    if (type === "custom") {
      if (
        this.element.querySelector(
          ".form-kit__control-custom .tag-chooser, .form-kit__control-custom .tag-group-chooser, .form-kit__control-tag-chooser"
        )
      ) {
        return "tag-chooser";
      }

      throw new Error("Unknown custom control");
    }

    if (this.element.classList.contains("select-kit")) {
      return "tag-chooser";
    }

    throw new Error("Unknown field control");
  }

  get tagChooserSelector() {
    if (this.element.dataset.name) {
      return `[data-name="${this.element.dataset.name}"] .select-kit`;
    }

    if (this.multiSelectElement?.id) {
      return `#${CSS.escape(this.multiSelectElement.id)}`;
    }

    if (this.element.id && this.element.classList.contains("select-kit")) {
      return `#${this.element.id}`;
    }

    throw new Error("Unable to resolve tag chooser selector");
  }

  get dSelectControl() {
    return dSelect(this.dSelectElement);
  }

  get dSelectElement() {
    return this.element.matches(".d-select")
      ? this.element
      : this.element.querySelector(
          ".form-kit__control-custom .d-select, .form-kit__control-select.d-select, .form-kit__control-tag-chooser.d-select, .form-kit__control-category-chooser.d-select"
        );
  }

  get multiSelectElement() {
    return this.element.querySelector(
      ".form-kit__control-custom .multi-select, .form-kit__control-select.multi-select"
    );
  }

  get multiSelectKit() {
    return selectKit(`#${CSS.escape(this.multiSelectElement.id)}`);
  }

  get tagChooserKit() {
    return selectKit(this.tagChooserSelector);
  }

  /**
   * For elements that have a single input element, this returns that element.
   *
   * @throws {Error} If the control type does not have a single input element.
   * @returns {HTMLElement} The input element for the control.
   */
  get inputElement() {
    switch (this.controlType) {
      case "input":
      case "input-text":
      case "input-date":
      case "input-email":
      case "input-number":
      case "password":
      case "checkbox":
        return this.element.querySelector("input");
      case "code":
        return this.element.querySelector(".cm-content");
      case "textarea":
      case "composer":
        return this.element.querySelector("textarea");
      case "toggle":
        return this.element.querySelector("button");
      case "select":
        return this.element.querySelector("select");
      case "color":
        return this.element.querySelector(".form-kit__control-color-input-hex");
      default:
        throw new Error(`Unsupported control type: ${this.controlType}`);
    }
  }

  get pickerElement() {
    if (this.controlType !== "color") {
      throw new Error(`Unsupported control type: ${this.controlType}`);
    }
    return this.element.querySelector(".d-color-input__picker");
  }

  value() {
    switch (this.resolvedControlType) {
      case "d-select":
      case "d-select-multiple":
        return this.dSelectControl.element().dataset.value;
      case "input-number":
        return parseInt(this.inputElement.value, 10);
      case "code":
        return codeEditorValue(this.element.querySelector(".code-editor"));
      // String-based controls fall through to return raw value
      case "input":
      case "input-text":
      case "input-date":
      case "input-email":
      case "password":
      case "textarea":
      case "composer":
      case "color":
      case "select":
        return this.inputElement.value;
      // Boolean-based controls return checked state
      case "checkbox":
      case "toggle":
        return this.inputElement.checked;
      case "icon":
        return (
          this.element.querySelector(".d-icon-grid-picker")?.dataset?.value ||
          null
        );
      case "category-chooser":
      case "tag-chooser":
        return this.dSelectElement
          ? this.dSelectElement.dataset.value
          : this.element.querySelector(".select-kit-header")?.dataset?.value;
      case "multi-select":
        return this.element.querySelector(".select-kit-header")?.dataset?.value;
      default:
        throw new Error(`Unsupported control type: ${this.controlType}`);
    }
  }

  /**
   * The values a select field offers, in order. The none option reads as `NO_VALUE_OPTION`
   * whichever control renders the field.
   *
   * @returns {Promise<string[]>}
   */
  async options() {
    switch (this.resolvedControlType) {
      case "select":
        return [...this.element.querySelectorAll("select option")].map((node) =>
          node.getAttribute("value")
        );
      case "d-select":
      case "d-select-multiple": {
        const control = this.dSelectControl;
        await control.open();
        const dom = new DSelectDOM(this.dSelectElement);
        const values = dom
          .options(dom.panel)
          .map((option) =>
            option.classList.contains("--none")
              ? NO_VALUE_OPTION
              : option.dataset.value
          );
        await control.close();
        return values;
      }
      default:
        throw new Error(
          `Unsupported control type: ${this.resolvedControlType}`
        );
    }
  }

  async fillIn(value) {
    if (this.controlType === "code") {
      await fillInCodeEditor(this.element.querySelector(".code-editor"), value);
      return;
    }

    await fillIn(this.inputElement, value);
  }

  async toggle() {
    switch (this.controlType) {
      case "password":
        await click(
          this.element.querySelector(".form-kit__control-password-toggle")
        );
        break;
      case "checkbox":
        await click(this.inputElement);
        break;
      case "toggle":
        await click(this.inputElement);
        break;
      default:
        throw new Error(`Unsupported control type: ${this.controlType}`);
    }
  }

  async accept() {
    if (this.controlType !== "question") {
      throw new Error(`Unsupported control type: ${this.controlType}`);
    }

    await click(
      this.element.querySelector(".form-kit__control-radio[value='true']")
    );
  }

  async refuse() {
    if (this.controlType !== "question") {
      throw new Error(`Unsupported control type: ${this.controlType}`);
    }

    await click(
      this.element.querySelector(".form-kit__control-radio[value='false']")
    );
  }

  async setDay(day) {
    if (this.controlType !== "calendar") {
      throw new Error(`Unsupported control type: ${this.controlType}`);
    }

    await click(
      this.element.querySelector(`.pika-day[data-pika-day="${day}"]`)
    );
  }

  async setTime(time) {
    if (this.controlType !== "calendar") {
      throw new Error(`Unsupported control type: ${this.controlType}`);
    }

    await fillIn(this.element.querySelector("input[type='time']"), time);
  }

  isDisabled() {
    return this.inputElement.disabled;
  }

  hasPrefix() {
    if (this.controlType !== "color") {
      throw new Error(`Unsupported control type: ${this.controlType}`);
    }
    return !!this.element.querySelector(".d-color-input__prefix");
  }

  swatches() {
    if (this.controlType !== "color") {
      throw new Error(`Unsupported control type: ${this.controlType}`);
    }
    const swatchElements = this.element.querySelectorAll(
      ".form-kit__control-color-swatch"
    );
    return [...swatchElements].map((swatch) => ({
      color: swatch.dataset.color,
      isUsed: swatch.classList.contains("is-used"),
      isDisabled: swatch.disabled,
    }));
  }

  async select(value) {
    switch (this.resolvedControlType) {
      case "d-select":
      case "d-select-multiple": {
        const control = this.dSelectControl;
        await control.select(value);
        await control.close();
        break;
      }
      case "multi-select": {
        const kit = this.multiSelectKit;
        await kit.expand();
        await kit.selectRowByValue(value);
        await kit.collapse();
        break;
      }
      case "category-chooser":
      case "tag-chooser": {
        if (this.dSelectElement) {
          const control = this.dSelectControl;
          await control.select(value);
          await control.close();
          break;
        }
        const kit = this.tagChooserKit;
        await kit.expand();
        await kit.selectRowByValue(value);
        await kit.collapse();
        break;
      }
      case "icon":
        await click(".d-icon-grid-picker-trigger");
        await waitFor(`[data-icon-id="${value}"]`);
        await click(`[data-icon-id="${value}"]`);
        break;
      case "select":
        this.inputElement.value = value;
        await triggerEvent(this.inputElement, "input");
        break;
      case "menu":
        const trigger = this.element.querySelector(
          ".fk-d-menu__trigger.form-kit__control-menu-trigger"
        );
        await click(trigger);
        const menu = document.body.querySelector(
          `[aria-labelledby="${trigger.id}"`
        );
        const item = menu.querySelector(
          `.form-kit__control-menu-item[data-value="${value}"] .btn`
        );
        await click(item);
        break;
      case "radio-group":
        const radio = this.element.querySelector(
          `input[type="radio"][value="${value}"]`
        );
        await click(radio);
        break;
      case "color":
        const swatch = this.element.querySelector(
          `.form-kit__control-color-swatch[data-color="${value.toUpperCase()}"]`
        );
        if (swatch) {
          await click(swatch);
        }
        break;
      default:
        throw new Error("Unsupported field type");
    }
  }

  /** Leaves a select field with no value: through its clear button, or its none option. */
  async selectNone() {
    switch (this.resolvedControlType) {
      case "select":
        await this.select(NO_VALUE_OPTION);
        break;
      case "d-select": {
        if (this.dSelectElement.querySelector(".d-select__clear")) {
          await this.dSelectControl.clear();
          break;
        }
        await this.dSelectControl.open();
        const dom = new DSelectDOM(this.dSelectElement);
        const none = dom
          .options(dom.panel)
          .find((option) => option.classList.contains("--none"));
        if (!none) {
          throw new Error("The select offers no none option");
        }
        await click(none);
        break;
      }
      default:
        throw new Error(
          `Unsupported control type: ${this.resolvedControlType}`
        );
    }
  }

  async selectByName(name) {
    if (this.resolvedControlType !== "tag-chooser") {
      throw new Error(`Unsupported control type: ${this.resolvedControlType}`);
    }

    if (this.dSelectElement) {
      const control = this.dSelectControl;
      await control.search(name);
      await control.selectByName(name);
      await control.close();
      return;
    }

    const kit = this.tagChooserKit;
    await kit.expand();
    await kit.selectRowByName(name);
    await kit.collapse();
  }

  async deselectByName(name) {
    if (this.resolvedControlType !== "tag-chooser") {
      throw new Error(`Unsupported control type: ${this.resolvedControlType}`);
    }

    if (this.dSelectElement) {
      const chip = [
        ...this.dSelectElement.querySelectorAll(".d-select__chip"),
      ].find((element) => element.dataset.name === name);
      if (!chip) {
        throw new Error(`Selected tag ${name} not found`);
      }
      const control = this.dSelectControl;
      await control.remove(chip.dataset.value);
      await control.close();
      return;
    }

    const kit = this.tagChooserKit;
    await kit.expand();
    await kit.deselectItemByName(name);
    await kit.collapse();
  }

  async deselectByValue(value) {
    switch (this.resolvedControlType) {
      case "d-select-multiple": {
        const control = this.dSelectControl;
        await control.remove(value);
        await control.close();
        return;
      }
      case "multi-select": {
        const kit = this.multiSelectKit;
        await kit.expand();
        await kit.deselectItemByValue(value);
        await kit.collapse();
        return;
      }
      case "tag-chooser":
        break;
      default:
        throw new Error(
          `Unsupported control type: ${this.resolvedControlType}`
        );
    }

    if (this.dSelectElement) {
      const control = this.dSelectControl;
      await control.remove(value);
      await control.close();
      return;
    }

    const kit = this.tagChooserKit;
    await kit.expand();
    await kit.deselectItemByValue(value);
    await kit.collapse();
  }

  /**
   * Triggers any event on the input element of the field.
   *
   * @param {string} eventName - The name of the event to trigger.
   * @param {Record<string, unknown>} [options={}] - Additional options for the event.
   */
  async triggerEvent(eventName, options = {}) {
    await triggerEvent(this.inputElement, eventName, options);
  }
}

class Form {
  constructor(selector) {
    if (selector instanceof HTMLElement) {
      this.element = selector;
    } else {
      this.element = query(selector);
    }
  }

  async submit() {
    await triggerEvent(this.element, "submit");
  }

  async reset() {
    await triggerEvent(this.element, "reset");
  }

  field(name) {
    const fieldElement = this.element.querySelector(`[data-name="${name}"]`);

    if (!fieldElement) {
      throw new Error(`Field with name ${name} not found`);
    }

    return new Field(fieldElement);
  }

  control(selector) {
    return new Field(query(selector));
  }

  hasField(name) {
    return !!this.element.querySelector(`[data-name="${name}"]`);
  }
}

export default function form(selector = "form") {
  const helper = new Form(selector);

  return {
    async submit() {
      await helper.submit();
    },
    async reset() {
      await helper.reset();
    },
    field(name) {
      return helper.field(name);
    },

    control(controlSelector) {
      return helper.control(controlSelector);
    },

    hasField(name) {
      return helper.hasField(name);
    },
  };
}
