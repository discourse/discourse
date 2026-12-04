import Component from "@glimmer/component";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { waitForPromise } from "@ember/test-waiters";
import { modifier } from "ember-modifier";
import type Site from "discourse/models/site";
import { i18n } from "discourse-i18n";

/** Legacy global supplied by the application, without introducing a module import. */
declare const moment: typeof import("moment");

const DATE_FORMAT = "YYYY-MM-DD";

/** The picker controlling the input: Pikaday on desktop, the native date input on mobile. */
interface Picker {
  setDate?(date: Date | null, preventOnSelect?: boolean): void;
  destroy(): void;
}

/** The options that subclasses add to the Pikaday picker. */
export interface DDatePickerOptions {
  defaultDate?: Date | string | null;
  setDefaultDate?: boolean;
  minDate?: Date | null;
  maxDate?: Date | null;
}

interface DDatePickerSignature {
  Args: {
    /** The selected date, as a `YYYY-MM-DD` string or a `Date`. */
    value?: string | Date | null;

    /** Called with the picked date as a `YYYY-MM-DD` string. */
    onSelect?: (date: string) => void;

    /** The id of the wrapper element. */
    id?: string;

    /** The id of an element to render the calendar into, instead of popping up. */
    containerId?: string;

    /** The placeholder of the input. Defaults to the localized date format. */
    placeholder?: string;

    /** The earliest date that can be picked. */
    minDate?: Date | null;

    /** The latest date that can be picked. */
    maxDate?: Date | null;

    /** The date the calendar opens on, for subclasses that pick around one. */
    defaultDate?: string | Date | null;
  };
  Element: HTMLInputElement;
}

/**
 * A date input that opens a calendar on desktop and uses the native date picker on
 * mobile.
 */
export default class DDatePicker extends Component<DDatePickerSignature> {
  @service declare site: Site;

  loadDatePicker = modifier((element: HTMLElement) => {
    if (this.site.mobileView) {
      this._loadNativePicker(element);
    } else {
      const container = this.args.containerId
        ? document.getElementById(this.args.containerId)
        : null;
      this._loadPikadayPicker(element, container);
    }

    return () => {
      this._picker?.destroy();
      this._picker = null;
    };
  });

  _picker: Picker | null = null;

  get placeholder() {
    return this.args.placeholder || i18n("dates.placeholder");
  }

  get inputValue() {
    const { value } = this.args;
    return value instanceof Date ? moment(value).format(DATE_FORMAT) : value;
  }

  get inputType() {
    return this.site.mobileView ? "date" : "text";
  }

  async _loadPikadayPicker(
    element: HTMLElement,
    container: HTMLElement | null
  ) {
    const { default: Pikaday } = await waitForPromise(import("pikaday"));

    schedule("afterRender", () => {
      if (this.isDestroying) {
        return;
      }

      const options = {
        field: element.querySelector(".date-picker"),
        container: container || null,
        bound: container === null,
        format: DATE_FORMAT,
        firstDay: 1,
        minDate: this.args.minDate,
        maxDate: this.args.maxDate,
        i18n: {
          previousMonth: i18n("dates.previous_month"),
          nextMonth: i18n("dates.next_month"),
          months: moment.months(),
          weekdays: moment.weekdays(),
          weekdaysShort: moment.weekdaysMin(),
        },
        onSelect: (date: Date) => this._handleSelection(date),
      };

      const picker: Picker = new Pikaday(Object.assign(options, this._opts()));
      this._picker = picker;

      if (this.args.value) {
        picker.setDate?.(moment(this.args.value).toDate(), true);
      } else {
        picker.setDate?.(null);
      }
    });
  }

  _loadNativePicker(element: HTMLElement) {
    const input = element.querySelector<HTMLInputElement>("input.date-picker");
    if (input) {
      input.onchange = () => this._handleSelection(input.value);
    }
    this._picker = { destroy: () => {} };
  }

  _handleSelection(value: Date | string) {
    if (this.isDestroying) {
      return;
    }

    this.args.onSelect?.(moment(value).format(DATE_FORMAT));
  }

  _opts(): DDatePickerOptions | null {
    return null;
  }

  <template>
    <div class="date-picker-wrapper" id={{@id}} {{this.loadDatePicker}}>
      <input
        autocomplete="off"
        placeholder={{this.placeholder}}
        type={{this.inputType}}
        value={{this.inputValue}}
        ...attributes
        class="date-picker"
      />
    </div>
  </template>
}
