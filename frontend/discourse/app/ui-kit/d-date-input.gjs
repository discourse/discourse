/* eslint-disable ember/no-classic-components, ember/require-tagless-components */
import Component, { Input } from "@ember/component";
import { on } from "@ember/modifier";
import { action, computed } from "@ember/object";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { waitForPromise } from "@ember/test-waiters";
import { classNames } from "@ember-decorators/component";
import { on as onEvent } from "@ember-decorators/object";
import { Promise } from "rsvp";
import { i18n } from "discourse-i18n";

/**
 * @typedef {Object} DateInputPicker
 * @property {(date: import("moment").Moment | Date | string | null, preventOnSelect?: boolean) => void} setDate
 * @property {(date: import("moment").Moment | Date | string | null | undefined) => void} setMinDate
 * @property {() => void} hide
 * @property {() => void} destroy
 */

// Mirrors the field order and separators Android's native date input uses,
// which follow the browser locale rather than the site locale. Day 31 keeps
// the order unambiguous.
function numericDatePlaceholder() {
  const sample = new Date(new Date().getFullYear(), 11, 31);

  return new Intl.DateTimeFormat(undefined, {
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(sample);
}

function isInputDateSupported() {
  const input = document.createElement("input");
  const value = "a";
  input.setAttribute("type", "date");
  input.setAttribute("value", value);
  return input.value !== value;
}

@classNames("d-date-input")
export default class DDateInput extends Component {
  @service capabilities;

  /** @type {import("moment").Moment | Date | string | null | undefined} */
  date = null;
  useNativePicker = isInputDateSupported();

  /** @type {DateInputPicker | null} */
  _picker = null;

  @computed("_placeholder", "useNativePicker")
  get placeholder() {
    if (this._placeholder) {
      return this._placeholder;
    }

    // iOS shows the chosen date in words, so a numeric pattern would mislead.
    if (this.useNativePicker && this.capabilities.isAndroid) {
      return numericDatePlaceholder();
    }

    return i18n("dates.placeholder");
  }

  set placeholder(value) {
    this.set("_placeholder", value);
  }

  @computed("site.mobileView")
  get inputType() {
    return this.useNativePicker ? "date" : "text";
  }

  click(event) {
    event.stopPropagation();
  }

  didInsertElement() {
    super.didInsertElement(...arguments);

    schedule("afterRender", () => {
      if (!this.element || this.isDestroying) {
        return;
      }

      let promise;
      const container = document.getElementById(this.containerId);

      if (this.useNativePicker) {
        promise = this._loadNativePicker(container);
      } else {
        promise = this._loadPikadayPicker(container);
      }

      promise.then((picker) => {
        this._picker = picker;

        if (this._picker && this.date) {
          const parsedDate =
            this.date instanceof moment ? this.date : moment(this.date);
          this._picker.setDate(parsedDate, true);
        }
      });
    });
  }

  didUpdateAttrs() {
    super.didUpdateAttrs(...arguments);

    if (this._picker && this.date) {
      const parsedDate =
        this.date instanceof moment ? this.date : moment(this.date);
      this._picker.setDate(parsedDate, true);
    }

    if (this._picker) {
      this._picker.setMinDate(this.relativeDate);
    }

    if (this._picker && !this.date) {
      this._picker.setDate(null);
    }
  }

  @action
  onChangeDate(event) {
    this._toggleHasValueClass(event.target.value);
    this._handleSelection(event.target.value);
  }

  async _loadPikadayPicker(container) {
    const { default: Pikaday } = await waitForPromise(import("pikaday"));

    const defaultOptions = {
      field: this.element.querySelector(".date-picker"),
      container: container || this.element.querySelector(".picker-container"),
      bound: container === null,
      format: "LL",
      firstDay: 1,
      i18n: {
        previousMonth: i18n("dates.previous_month"),
        nextMonth: i18n("dates.next_month"),
        months: moment.months(),
        weekdays: moment.weekdays(),
        weekdaysShort: moment.weekdaysShort(),
      },
      onSelect: (date) => this._handleSelection(date),
    };

    if (this.relativeDate) {
      defaultOptions.minDate = moment(this.relativeDate).toDate();
    }

    const picker = new Pikaday({ ...defaultOptions, ...this._opts() });
    const pikadaySetMinDate = picker.setMinDate.bind(picker);
    picker.setMinDate = (date) =>
      pikadaySetMinDate(date ? moment(date).toDate() : null);

    return picker;
  }

  _loadNativePicker(container) {
    const wrapper = container || this.element;
    const picker = wrapper.querySelector("input.date-picker");
    picker.onchange = () => this._handleSelection(picker.value);
    picker.hide = () => {
      /* do nothing for native */
    };
    picker.destroy = () => {
      /* do nothing for native */
    };
    picker.setDate = (date) => {
      picker.value = date ? moment(date).format("YYYY-MM-DD") : null;
      this._toggleHasValueClass(picker.value);
    };
    picker.setMinDate = (date) => {
      const min = date ? moment(date).format("YYYY-MM-DD") : "";

      // Assigning `min`, even to its current value, resets the browser's
      // in-progress segment typing, so a year typed digit by digit would be
      // cut short by the update each keystroke triggers.
      if (picker.min !== min) {
        picker.min = min;
      }
    };

    if (this.date) {
      picker.setDate(this.date);
    }

    if (this.relativeDate) {
      picker.setMinDate(this.relativeDate);
    }

    return Promise.resolve(picker);
  }

  _handleSelection(value) {
    if (!this.element || this.isDestroying) {
      return;
    }

    if (this.onChange) {
      this.onChange(value ? moment(value) : null);
    }
  }

  @onEvent("willDestroyElement")
  _destroy() {
    if (this._picker) {
      this._picker.destroy();
      this._picker = null;
    }
  }

  _opts() {
    return null;
  }

  _toggleHasValueClass(value) {
    const input = this.element.querySelector(".date-picker");
    if (!input) {
      return;
    }

    if (value) {
      input.classList.add("--has-value");
    } else {
      input.classList.remove("--has-value");
    }
  }

  <template>
    <Input
      class="date-picker"
      id={{this.inputId}}
      max="9999-12-31"
      placeholder={{this.placeholder}}
      ...attributes
      @type={{this.inputType}}
      @value={{readonly this.value}}
      {{on "input" this.onChangeDate}}
    />

    {{#unless this.useGlobalPickerContainer}}
      <div class="picker-container"></div>
    {{/unless}}
  </template>
}
