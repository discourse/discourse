import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { untrack } from "@glimmer/validator";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { waitForPromise } from "@ember/test-waiters";
import { modifier } from "ember-modifier";
import type { MomentInput } from "moment";
import EscapeLayer from "discourse/lib/-internals/escape-layer";
import type { CapabilitiesService } from "discourse/services/capabilities";
import {
  dayButtonDate,
  handleDayKeyDown,
} from "discourse/ui-kit/d-date-picker";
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
  isOpen(): boolean;
  destroy(): void;
}

interface DDateInputSignature {
  Args: {
    /** The selected date. */
    date?: DateArg;

    /** The earliest date that can be picked. */
    relativeDate?: DateArg;

    /** Called with the picked day at local midnight, or `null` when the input is cleared. */
    onChange?: (date: DDateInputDate | null) => void;

    /**
     * The placeholder of the input. Defaults to a sample date in Android's native
     * picker and to the localized date format elsewhere.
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
     * has one. Read on mount.
     */
    useNativePicker?: boolean;

    /** The moment format the calendar displays and parses. Defaults to `LL`. Read on mount. */
    format?: string;

    /** The name of the input. */
    name?: string;

    /** The accessible name of the input. */
    ariaLabel?: string;

    /** The id of an element to render the calendar into, instead of popping up. Read on mount. */
    containerId?: string;

    /** Whether the calendar pops up from the document body instead of the component. */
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

function isBeforeMin(input: HTMLInputElement) {
  return !!input.value && !!input.min && input.value < input.min;
}

function parseDate(date: DateArg) {
  return moment(date as MomentInput);
}

function toIsoDay(date: DateArg) {
  const day = date ? parseDate(date) : null;
  return day?.isValid() ? day.format("YYYY-MM-DD") : "";
}

// Pikaday shows the browser-local day, so keep the date's own calendar day.
function toPikadayDate(date: DateArg) {
  const day = toIsoDay(date);
  return day ? moment(day).toDate() : null;
}

// Lenient parsing skips what it can't match (`LL` reads 06/15/2025 as
// January 6, 2015), so only complete matches count.
function parseCalendarDate(text: string, format: string) {
  const value = text.trim();
  const date = [
    moment(value, format),
    moment(value, moment.ISO_8601),
    moment(value, "L"),
  ].find((candidate) => {
    const { unusedTokens, unusedInput } = candidate.parsingFlags();
    return candidate.isValid() && !unusedTokens.length && !unusedInput.length;
  });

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

  // An open popup takes Escape from the modals and menus below it.
  #escapeLayer = new EscapeLayer(this, () => !!this.#picker.value?.isOpen());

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

  /** The first sync would overwrite text typed while the picker loads. */
  get isLoading() {
    return !this.#picker.value;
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

    if (this.useNativePicker) {
      this.#handleNativeValue(input);
    } else if (!input.value) {
      // Pikaday reports committed calendar edits via onSelect, so only forward clears.
      this.#handleSelection(input.value);
    }
  }

  #loadPicker(element: HTMLElement) {
    return this.useNativePicker
      ? this.#loadNativePicker(element)
      : this.#loadPikadayPicker(element);
  }

  async #loadPikadayPicker(element: HTMLElement): Promise<DateInputPicker> {
    const { default: Pikaday } = await waitForPromise(import("pikaday"));
    const container = this.args.containerId
      ? document.getElementById(this.args.containerId)
      : null;

    const field = element.querySelector<HTMLInputElement>(".date-picker")!;
    const format = this.args.format ?? "LL";
    const bound = container === null;
    let min: Date | null = null;

    const picker = new Pikaday({
      field,
      container: container || element.querySelector(".picker-container"),
      bound,
      format,
      firstDay: 1,
      i18n: {
        previousMonth: i18n("dates.previous_month"),
        nextMonth: i18n("dates.next_month"),
        months: moment.months(),
        weekdays: moment.weekdays(),
        weekdaysShort: moment.weekdaysShort(),
      },
      parse: (value: string) => parseCalendarDate(value, format),
      // Pikaday's document-wide handler edits the date from keys pressed in
      // the field or anywhere else on the page.
      keyboardInput: false,
      blurFieldOnSelect: false,
      // Pikaday's patch then leaves the field's own label alone.
      ariaLabel: null,
      // The popup hides once the field loses focus, so Tab must skip it.
      onDraw: bound
        ? (drawn: { el: HTMLElement }) =>
            drawn.el
              .querySelectorAll("button")
              .forEach((button) => button.setAttribute("tabindex", "-1"))
        : undefined,
      // Expanded, the field keeps Enter from modals, so it commits the text.
      onOpen: bound
        ? () => field.setAttribute("aria-expanded", "true")
        : undefined,
      onClose: bound
        ? () => field.setAttribute("aria-expanded", "false")
        : undefined,
      onSelect: (date: Date) => this.#handleSelection(date),
    });

    picker.el.addEventListener("keydown", (event) =>
      handleDayKeyDown(picker, event)
    );

    if (bound) {
      field.setAttribute("role", "combobox");
      field.setAttribute("aria-haspopup", "grid");
      field.setAttribute("aria-expanded", "false");
      const isEscape = (event: KeyboardEvent) =>
        event.key === "Escape" && this.#escapeLayer.isTop(event);

      // Tab skips the popup, so ArrowDown enters it.
      field.addEventListener("keydown", (event) => {
        if (isEscape(event)) {
          // Escape fires no change, and a closed field leaves Enter to modals.
          if (field.value !== picker.toString()) {
            field.dispatchEvent(new Event("change"));
          }
          picker.hide();
        } else if (event.key === "ArrowDown") {
          event.preventDefault();
          picker.show();
          (
            picker.el.querySelector<HTMLElement>(
              "td.is-selected:not(.is-disabled) > .pika-day"
            ) ??
            picker.el.querySelector<HTMLElement>(
              "td:not(.is-disabled) > .pika-day"
            )
          )?.focus();
        }
      });

      // An expanded field keeps Enter from modals, which commits the edit.
      field.addEventListener("input", () => picker.show());

      picker.el.addEventListener("keydown", (event) => {
        const target = event.target as HTMLElement;
        const pick = event.key === "Enter" || event.key === " ";

        if (pick && target.matches("td:not(.is-selected) > .pika-day")) {
          picker.setDate(dayButtonDate(target));
        }

        if (pick || isEscape(event) || event.key === "Tab") {
          // Tab then moves on from the field, wherever the popup is mounted.
          if (event.key !== "Tab") {
            event.preventDefault();
          }

          field.focus();
          picker.hide();
        }
      });

      picker.el.addEventListener("focusout", (event) => {
        const next = event.relatedTarget as Node | null;

        // Redraws blur without a target, and the field keeps its calendar open.
        if (next && next !== field && !picker.el.contains(next)) {
          picker.hide();
        }
      });
    }

    return {
      sync: (date, minDate) => {
        const day = toPikadayDate(date);
        const newMin = toPikadayDate(minDate);
        const dayChanged = day?.getTime() !== picker.getDate()?.getTime();

        // setDate dispatches change, shows the date's month and clamps it to
        // the minimum, so skip unchanged days and lift the minimum first.
        if (dayChanged) {
          picker.setMinDate(null);
          picker.setDate(day, true);
        }

        // Redrawing drops the focus of a day in the calendar.
        if (dayChanged || newMin?.getTime() !== min?.getTime()) {
          picker.setMinDate(newMin);
          min = newMin;
        }

        // Pikaday keeps showing a month before the minimum, with every day
        // disabled.
        const { year, month } = picker.calendars[0];
        if (
          min &&
          year * 12 + month < min.getFullYear() * 12 + min.getMonth()
        ) {
          picker.gotoDate(min);
        }
      },
      isOpen: () => bound && picker.isVisible(),
      destroy: () => picker.destroy(),
    };
  }

  #loadNativePicker(element: HTMLElement): Promise<DateInputPicker> {
    const input = element.querySelector<HTMLInputElement>("input.date-picker")!;
    input.onchange = () => this.#handleNativeValue(input);
    // Like the calendar, commit a date before the minimum as the minimum.
    input.onblur = () => {
      if (isBeforeMin(input)) {
        input.value = input.min;
        this.#handleSelection(input.value);
      }
    };

    return Promise.resolve({
      sync: (date, minDate) => {
        const min = toIsoDay(minDate);
        const value = toIsoDay(date);

        // Assigning `min` or `value`, even unchanged, resets the browser's
        // in-progress segment typing.
        if (input.min !== min) {
          input.min = min;
        }

        if (input.value !== value) {
          input.value = value;
          toggleHasValueClass(input, value);
        }
      },
      isOpen: () => false,
      destroy: () => {},
    });
  }

  // A date before the minimum may be a step in typing the year, so it waits
  // for blur.
  #handleNativeValue(input: HTMLInputElement) {
    if (!isBeforeMin(input)) {
      this.#handleSelection(input.value);
    }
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
        readonly={{this.isLoading}}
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
