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
const DAY_OFFSETS = new Map([
  ["ArrowLeft", -1],
  ["ArrowRight", 1],
  ["ArrowUp", -7],
  ["ArrowDown", 7],
]);

export function dayButtonDate(button: HTMLElement) {
  const { pikaYear, pikaMonth, pikaDay } = button.dataset;
  return new Date(Number(pikaYear), Number(pikaMonth), Number(pikaDay));
}

export function handleDayKeyDown(picker: Pikaday, event: KeyboardEvent) {
  const offset = DAY_OFFSETS.get(event.key);
  const target = event.target as HTMLElement;
  if (!offset || !target.matches("td:not(.is-disabled) > .pika-day")) {
    return;
  }

  event.preventDefault();
  const date = dayButtonDate(target);
  date.setDate(date.getDate() + offset);
  picker.setDate(date);
  // Redrawing replaces the focused button
  picker.el.querySelector<HTMLElement>("td.is-selected > .pika-day")?.focus();
}

// Pikaday only reacts to mousedown, which keyboard activation doesn't fire
function handleKeyboardClick(picker: Pikaday, event: MouseEvent) {
  const target = event.target as HTMLElement;
  if (event.detail !== 0 || target.closest(".is-disabled")) {
    return;
  }

  let focusSelector;
  if (target.matches(".pika-prev")) {
    picker.prevMonth();
    focusSelector = ".pika-prev";
  } else if (target.matches(".pika-next")) {
    picker.nextMonth();
    focusSelector = ".pika-next";
  } else if (target.matches(".pika-day")) {
    picker.setDate(dayButtonDate(target));
    focusSelector = "td.is-selected > .pika-day";
  } else {
    return;
  }

  picker.el.querySelector<HTMLElement>(focusSelector)?.focus();
}

/** The options that subclasses add to the Pikaday picker. */
export interface DDatePickerOptions {
  defaultDate?: Date | string | null;
  setDefaultDate?: boolean;
  minDate?: Date | null;
  maxDate?: Date | null;
}

type PickerValue = string | Date | null | undefined;
type PickerBound = Date | null | undefined;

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
      this.#appliedBounds = null;
    };
  });

  syncPicker = modifier(
    (
      _element: HTMLElement,
      [value, minDate, maxDate]: [PickerValue, PickerBound, PickerBound]
    ) => {
      if (!this.args.containerId || this.site.mobileView || !this.#picker) {
        return;
      }

      this.#syncBounds(this.#picker, minDate, maxDate);
      this.#syncSelection(this.#picker, value);
    }
  );

  #picker: Pikaday | null = null;
  #appliedBounds: string | null = null;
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

  // Redrawing on every update would drop the focus from the day buttons
  #syncBounds(picker: Pikaday, minDate: PickerBound, maxDate: PickerBound) {
    const bounds = `${minDate?.getTime()}-${maxDate?.getTime()}`;
    if (bounds === this.#appliedBounds) {
      return;
    }

    this.#appliedBounds = bounds;
    // Pikaday resets the passed dates to the start of the day
    picker.setMinDate(minDate ? new Date(minDate) : null);
    picker.setMaxDate(maxDate ? new Date(maxDate) : null);
  }

  #exceededBound(date: import("moment").Moment) {
    const { minDate, maxDate } = this.args;
    if (minDate && date.isBefore(minDate, "day")) {
      return minDate;
    }
    if (maxDate && date.isAfter(maxDate, "day")) {
      return maxDate;
    }
  }

  #syncSelection(picker: Pikaday, value: PickerValue) {
    const date = value ? moment(value) : null;
    // An inline picker would highlight the nearest bound instead
    const outOfRange =
      this.args.containerId && date && this.#exceededBound(date);
    const selection = outOfRange ? null : (date?.toDate() ?? null);

    if (selection?.toDateString() !== picker.getDate()?.toDateString()) {
      picker.setDate(selection, true);
    }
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
      // Arrow keys on the document would edit an always-visible picker
      keyboardInput: !container,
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
    if (container) {
      this.#syncBounds(picker, this.args.minDate, this.args.maxDate);
      picker.el.addEventListener("keydown", (event) =>
        handleDayKeyDown(picker, event)
      );
      picker.el.addEventListener("click", (event) =>
        handleKeyboardClick(picker, event)
      );
    }
    this.#syncSelection(picker, this.args.value);

    // Pikaday opens on today's month even if it has no selectable days
    const opened = this.args.value ? moment(this.args.value) : moment();
    const bound = container && !picker.getDate() && this.#exceededBound(opened);
    if (bound) {
      picker.gotoDate(bound);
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
      {{this.syncPicker @value @minDate @maxDate}}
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
