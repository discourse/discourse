import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { untrack } from "@glimmer/validator";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { waitForPromise } from "@ember/test-waiters";
import { modifier } from "ember-modifier";
import type { MomentInput } from "moment";
import type { CapabilitiesService } from "discourse/services/capabilities";
import { i18n } from "discourse-i18n";

/** Legacy global supplied by the application, without introducing a module import. */
declare const moment: typeof import("moment");

/**
 * A date as a moment, typed by shape so that the published declarations don't import
 * the moment types.
 */
export interface DDateInputDate {
  year(): number;
  month(): number;
  date(): number;
  hours(): number;
  minutes(): number;
}

/** A date as a moment, a `Date`, or a string moment can parse. */
type DateArg = DDateInputDate | Date | string | null | undefined;

interface DateInputPicker {
  sync(date: DateArg, minDate: DateArg): void;
  destroy(): void;
}

interface DDateInputSignature {
  Args: {
    /** The selected date. */
    date?: DateArg;

    /** The earliest date that can be picked. */
    relativeDate?: DateArg;

    /** Called with the picked date, or `null` when the input is cleared. */
    onChange?: (date: DDateInputDate | null) => void;

    /**
     * The placeholder of the input. Defaults to a sample date on Android and to the
     * localized date format elsewhere.
     */
    placeholder?: string;

    /** The id of the wrapper element. */
    id?: string;

    /** The id of the input. */
    inputId?: string;

    /** The tab order of the input. */
    tabindex?: number | string;

    /**
     * Whether to use the browser's date picker. Defaults to `true` where the browser
     * has one.
     */
    useNativePicker?: boolean;

    /** The moment format the calendar displays and parses. Defaults to `LL`. */
    format?: string;

    /** The name of the input. */
    name?: string;

    /** The accessible name of the input. */
    ariaLabel?: string;

    /** The id of an element to render the calendar into, instead of popping up. */
    containerId?: string;

    /** Whether the calendar renders outside the component. */
    useGlobalPickerContainer?: boolean;
  };
  Element: HTMLDivElement;
}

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

function parseDate(date: DateArg) {
  return moment(date as MomentInput);
}

function toIsoDay(date: DateArg) {
  return date ? parseDate(date).format("YYYY-MM-DD") : "";
}

// Pikaday shows the browser-local day, so keep the date's own calendar day.
function toPikadayDate(date: DateArg) {
  return date ? moment(toIsoDay(date)).toDate() : null;
}

// Lenient format parsing misreads ISO, RFC 2822 and numeric dates, so stricter
// parsers go first.
function parseCalendarDate(value: string, format?: string) {
  const date = [
    moment(value, format ?? "LL", true),
    moment(value, moment.ISO_8601),
    moment(value, moment.RFC_2822),
    ...(format ? [] : [moment(new Date(value))]),
    moment(value, format ?? "LL"),
  ].find((candidate) => candidate.isValid());

  return date?.toDate() ?? null;
}

function toggleHasValueClass(input: HTMLInputElement, value: string) {
  input.classList.toggle("--has-value", !!value);
}

/**
 * A date input that uses the native date picker where the browser has one, and a
 * calendar otherwise.
 */
export default class DDateInput extends Component<DDateInputSignature> {
  @service declare capabilities: CapabilitiesService;

  useNativePicker = this.args.useNativePicker ?? isInputDateSupported();

  // Mount-only, as syncPicker applies the args.
  setupPicker = modifier((element: HTMLElement) => {
    let destroyed = false;

    untrack(() => this.#loadPicker(element)).then((picker) => {
      // The import can finish after teardown, when nothing would destroy it.
      if (destroyed) {
        picker.destroy();
        return;
      }

      this.#picker.value = picker;
    });

    return () => {
      destroyed = true;
      this.#picker.value?.destroy();
    };
  });

  syncPicker = modifier(
    (_element: HTMLElement, [date, relativeDate]: [DateArg, DateArg]) => {
      this.#picker.value?.sync(date, relativeDate);
    }
  );

  #picker = tracked<DateInputPicker | null>(null);

  get placeholder() {
    if (this.args.placeholder) {
      return this.args.placeholder;
    }

    // iOS shows the chosen date in words, so a numeric pattern would mislead.
    if (this.useNativePicker && this.capabilities.isAndroid) {
      return numericDatePlaceholder();
    }

    return i18n("dates.placeholder");
  }

  get inputType() {
    return this.useNativePicker ? "date" : "text";
  }

  @action
  stopPropagation(event: Event) {
    event.stopPropagation();
  }

  @action
  onChangeDate(event: Event) {
    const input = event.target as HTMLInputElement;
    toggleHasValueClass(input, input.value);

    if (this.useNativePicker || !input.value) {
      this.#handleSelection(input.value);
      return;
    }

    // Pikaday reports committed calendar edits via onSelect once it has loaded.
    if (!this.#picker.value) {
      const date = parseCalendarDate(input.value, this.args.format);

      if (date) {
        this.#handleSelection(date);
      }
    }
  }

  #loadPicker(element: HTMLElement) {
    const container = this.args.containerId
      ? document.getElementById(this.args.containerId)
      : null;

    return this.useNativePicker
      ? this.#loadNativePicker(element)
      : this.#loadPikadayPicker(element, container);
  }

  async #loadPikadayPicker(
    element: HTMLElement,
    container: HTMLElement | null
  ): Promise<DateInputPicker> {
    const { default: Pikaday } = await waitForPromise(import("pikaday"));

    const picker = new Pikaday({
      field: element.querySelector(".date-picker"),
      container: container || element.querySelector(".picker-container"),
      bound: container === null,
      format: this.args.format ?? "LL",
      firstDay: 1,
      i18n: {
        previousMonth: i18n("dates.previous_month"),
        nextMonth: i18n("dates.next_month"),
        months: moment.months(),
        weekdays: moment.weekdays(),
        weekdaysShort: moment.weekdaysShort(),
      },
      parse: (value: string) => parseCalendarDate(value, this.args.format),
      onSelect: (date: Date) => this.#handleSelection(date),
      // Pikaday replaces the field's label with this on every draw.
      ...(this.args.ariaLabel && { ariaLabel: this.args.ariaLabel }),
    });

    return {
      sync: (date, minDate) => {
        const day = toPikadayDate(date);

        // Setting a date dispatches a change event and shows its month.
        if (day?.getTime() !== picker.getDate()?.getTime()) {
          // Pikaday clamps the date to the minimum, so lift it to keep
          // showing @date as the native input does.
          picker.setMinDate(null);
          picker.setDate(day, true);
        }

        picker.setMinDate(toPikadayDate(minDate));
      },
      destroy: () => picker.destroy(),
    };
  }

  #loadNativePicker(element: HTMLElement): Promise<DateInputPicker> {
    const input = element.querySelector<HTMLInputElement>("input.date-picker")!;
    input.onchange = () => this.#handleSelection(input.value);

    return Promise.resolve({
      sync: (date, minDate) => {
        const min = toIsoDay(minDate);
        const value = toIsoDay(date);

        // Assigning `min` or `value`, even unchanged, resets the browser's
        // in-progress segment typing, e.g. cutting short a year typed digit by
        // digit or wiping the other segments when one is cleared.
        if (input.min !== min) {
          input.min = min;
        }

        if (input.value !== value) {
          input.value = value;
          toggleHasValueClass(input, value);
        }
      },
      destroy: () => {},
    });
  }

  #handleSelection(value: Date | string) {
    if (this.isDestroying) {
      return;
    }

    this.args.onChange?.(value ? moment(value) : null);
  }

  <template>
    {{! eslint-disable-next-line ember/template-no-invalid-interactive }}
    <div
      class="d-date-input"
      id={{@id}}
      ...attributes
      {{on "click" this.stopPropagation}}
      {{this.setupPicker}}
    >
      <input
        aria-label={{@ariaLabel}}
        autocomplete={{unless this.useNativePicker "off"}}
        class="date-picker"
        id={{@inputId}}
        max="9999-12-31"
        name={{@name}}
        placeholder={{this.placeholder}}
        tabindex={{@tabindex}}
        type={{this.inputType}}
        {{on "input" this.onChangeDate}}
        {{this.syncPicker @date @relativeDate}}
      />

      {{#unless @useGlobalPickerContainer}}
        <div class="picker-container"></div>
      {{/unless}}
    </div>
  </template>
}
