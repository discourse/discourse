import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { waitForPromise } from "@ember/test-waiters";
import { modifier } from "ember-modifier";
import type Pikaday from "pikaday";
import type Site from "discourse/models/site";
import { i18n } from "discourse-i18n";

/** Legacy global supplied by the application, without introducing a module import. */
declare const moment: typeof import("moment");

const DATE_FORMAT = "YYYY-MM-DD";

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

    /** Called with the picked date as a `YYYY-MM-DD` string, or `""` when cleared. */
    onSelect?: (date: string) => void;

    /**
     * Called as the user types, before the field commits the text on blur, with the
     * date parsed as on blur, or `""` when the text isn't a date. Lets a form submitted
     * with Enter see the typed date. Partial text can parse to a date too.
     */
    onInput?: (date: string) => void;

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
  Element: HTMLDivElement;
}

/**
 * A date input that opens a calendar on desktop and uses the native date picker on
 * mobile.
 */
export default class DDatePicker extends Component<DDatePickerSignature> {
  @service declare site: Site;

  loadDatePicker = modifier((element: HTMLElement) => {
    if (this.site.mobileView) {
      return;
    }

    const container = this.args.containerId
      ? document.getElementById(this.args.containerId)
      : null;
    // A run torn down mid-import must not attach its calendar after the next run's.
    let cancelled = false;
    this.#loadPikadayPicker(element, container, () => cancelled);

    return () => {
      cancelled = true;
      this.#picker?.destroy();
      this.#picker = null;
    };
  });

  #picker: Pikaday | null = null;
  // The text behind the last typed date, so reporting a partial date doesn't
  // rewrite the field mid-typing.
  #typed: { text: string; date: string } | null = null;

  get placeholder() {
    return this.args.placeholder || i18n("dates.placeholder");
  }

  get inputValue() {
    const { value } = this.args;
    const date =
      value instanceof Date ? moment(value).format(DATE_FORMAT) : value;
    return this.#typed && this.#typed.date === (date || "")
      ? this.#typed.text
      : date;
  }

  get inputType() {
    return this.site.mobileView ? "date" : "text";
  }

  @action
  onInput(event: Event) {
    if (this.site.mobileView) {
      return;
    }

    const { value } = event.target as HTMLInputElement;
    // Pikaday ignores an emptied field on blur.
    if (!value) {
      this.#typed = null;
      this.#handleSelection("");
      return;
    }

    if (this.args.onInput) {
      const parsed = moment(value, DATE_FORMAT);
      const date = parsed.isValid() ? parsed.format(DATE_FORMAT) : "";
      this.#typed = { text: value, date };
      this.args.onInput(date);
    }
  }

  @action
  onChange(event: Event) {
    const input = event.target as HTMLInputElement;
    this.#typed = null;

    // Pikaday reports a Delete in its calendar only as a change. It also clears
    // itself on Backspace anywhere on the page, so only a clear made in this
    // picker counts.
    if (
      this.site.mobileView ||
      (!input.value && "firedBy" in event && this.#hasFocus(input))
    ) {
      this.#handleSelection(input.value);
    }
  }

  #hasFocus(input: HTMLInputElement) {
    const focused = document.activeElement;
    return focused === input || !!this.#picker?.el.contains(focused);
  }

  async #loadPikadayPicker(
    element: HTMLElement,
    container: HTMLElement | null,
    isCancelled: () => boolean
  ) {
    const { default: PikadayClass } = await waitForPromise(import("pikaday"));
    if (isCancelled()) {
      return;
    }

    const options = {
      field: element.querySelector(".date-picker"),
      container,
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
      onSelect: (date: Date) => {
        this.#typed = null;
        this.#handleSelection(date);
      },
    };

    const picker = new PikadayClass(Object.assign(options, this._opts()));
    this.#picker = picker;

    if (this.args.value) {
      picker.setDate(moment(this.args.value).toDate(), true);
    } else {
      picker.setDate(null);
    }
  }

  #handleSelection(value: Date | string) {
    if (this.isDestroying) {
      return;
    }

    this.args.onSelect?.(value ? moment(value).format(DATE_FORMAT) : "");
  }

  _opts(): DDatePickerOptions | null {
    return null;
  }

  <template>
    <div
      class="date-picker-wrapper"
      id={{@id}}
      ...attributes
      {{this.loadDatePicker}}
    >
      <input
        autocomplete="off"
        class="date-picker"
        placeholder={{this.placeholder}}
        type={{this.inputType}}
        value={{this.inputValue}}
        {{on "input" this.onInput}}
        {{on "change" this.onChange}}
      />
    </div>
  </template>
}
