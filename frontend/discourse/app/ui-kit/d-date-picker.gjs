/* eslint-disable ember/no-classic-components, ember/require-tagless-components */
import Component, { Input } from "@ember/component";
import { computed } from "@ember/object";
import { schedule } from "@ember/runloop";
import { waitForPromise } from "@ember/test-waiters";
import { classNames } from "@ember-decorators/component";
import { on } from "@ember-decorators/object";
import { i18n } from "discourse-i18n";

const DATE_FORMAT = "YYYY-MM-DD";
const DAY_OFFSETS = new Map([
  ["ArrowLeft", -1],
  ["ArrowRight", 1],
  ["ArrowUp", -7],
  ["ArrowDown", 7],
]);

function handleDayKeyDown(picker, event) {
  const offset = DAY_OFFSETS.get(event.key);
  if (!offset || !event.target.matches("td:not(.is-disabled) > .pika-day")) {
    return;
  }

  event.preventDefault();
  const { pikaYear, pikaMonth, pikaDay } = event.target.dataset;
  const day = moment([Number(pikaYear), Number(pikaMonth), Number(pikaDay)]);
  picker.setDate(day.add(offset, "days").toDate());
  // Pikaday rebuilds the day buttons when the selection changes.
  picker.el.querySelector("td.is-selected > .pika-day")?.focus();
}

@classNames("date-picker-wrapper")
export default class DDatePicker extends Component {
  /** @type {import("moment").Moment | Date | string | null | undefined} */
  value = null;

  /** @type {Date | null | undefined} */
  minDate = null;

  /** @type {Date | null | undefined} */
  maxDate = null;

  scopeKeyboardInput = false;

  #lastOutOfRangeBoundTime = null;
  #pickerMaxDateTime = null;
  #pickerMinDateTime = null;

  /** @type {{ calendars: { year: number, month: number }[], getDate: () => Date | null, setDate: (date: Date | string | null, preventOnSelect?: boolean) => void, setMinDate: (date: Date | null) => void, setMaxDate: (date: Date | null) => void, gotoDate: (date: Date) => void, destroy: () => void } | (HTMLInputElement & { hide: () => void, destroy: () => void }) | null} */
  _picker = null;

  @computed("_placeholder")
  get placeholder() {
    return this._placeholder || i18n("dates.placeholder");
  }

  set placeholder(value) {
    this.set("_placeholder", value);
  }

  @computed("site.mobileView")
  get inputType() {
    return this.site?.mobileView ? "date" : "text";
  }

  didUpdateAttrs() {
    super.didUpdateAttrs(...arguments);

    if (!this.containerId || !this._picker || !("setDate" in this._picker)) {
      return;
    }

    this.#syncPickerDate(this._picker);
  }

  #outOfRangeBound(date, unit = "day") {
    if (this.containerId) {
      if (this.minDate && date.isBefore(this.minDate, unit)) {
        return this.minDate;
      }
      if (this.maxDate && date.isAfter(this.maxDate, unit)) {
        return this.maxDate;
      }
    }
    return null;
  }

  #syncPickerBounds(picker, initialize) {
    const minDateTime = this.minDate?.getTime() ?? null;
    const maxDateTime = this.maxDate?.getTime() ?? null;

    // The constructor discards inverted bounds. Applying them individually disables every day.
    const applyBounds =
      !initialize ||
      (this.containerId &&
        minDateTime !== null &&
        maxDateTime !== null &&
        minDateTime > maxDateTime);
    const minChanged = applyBounds && minDateTime !== this.#pickerMinDateTime;
    const maxChanged = applyBounds && maxDateTime !== this.#pickerMaxDateTime;

    if (minChanged) {
      picker.setMinDate(minDateTime === null ? null : new Date(minDateTime));
    }
    if (maxChanged) {
      picker.setMaxDate(maxDateTime === null ? null : new Date(maxDateTime));
    }

    this.#pickerMinDateTime = minDateTime;
    this.#pickerMaxDateTime = maxDateTime;
    return minChanged || maxChanged;
  }

  #syncPickerMonth(picker, { year, month } = picker.calendars[0]) {
    const viewed = moment([year, month]);
    const target = this.#outOfRangeBound(viewed, "month") ?? viewed.toDate();
    const current = picker.calendars[0];
    if (
      current.year !== target.getFullYear() ||
      current.month !== target.getMonth()
    ) {
      picker.gotoDate(target);
    }
  }

  #syncPickerDate(picker, initialize = false) {
    const boundsChanged = this.#syncPickerBounds(picker, initialize);
    // Restoring a selection with setDate also navigates to its month.
    const browsedMonth = picker.calendars[0];

    const date = this.value ? moment(this.value) : null;
    const bound = this.#outOfRangeBound(date ?? moment());
    const selection = bound ? null : date;
    const selected = picker.getDate();
    if (
      initialize ||
      (selection ? !selection.isSame(selected, "day") : selected)
    ) {
      picker.setDate(selection?.toDate() ?? null, true);
    }

    const boundTime = bound?.getTime() ?? null;
    if (boundsChanged) {
      this.#syncPickerMonth(picker, browsedMonth);
    } else if (
      bound &&
      (initialize || date) &&
      this.#lastOutOfRangeBoundTime !== boundTime
    ) {
      picker.gotoDate(bound);
    }
    this.#lastOutOfRangeBoundTime = boundTime;
  }

  @on("didInsertElement")
  _loadDatePicker() {
    if (this.site.mobileView) {
      this._loadNativePicker();
    } else {
      const container = document.getElementById(this.containerId);
      this._loadPikadayPicker(container);
    }
  }

  async _loadPikadayPicker(container) {
    const { default: Pikaday } = await waitForPromise(import("pikaday"));

    schedule("afterRender", () => {
      const options = {
        field: this.element.querySelector(".date-picker"),
        container: container || null,
        bound: container === null,
        format: DATE_FORMAT,
        firstDay: 1,
        minDate: this.minDate,
        maxDate: this.maxDate,
        keyboardInput: !this.scopeKeyboardInput,
        i18n: {
          previousMonth: i18n("dates.previous_month"),
          nextMonth: i18n("dates.next_month"),
          months: moment.months(),
          weekdays: moment.weekdays(),
          weekdaysShort: moment.weekdaysMin(),
        },
        onSelect: (date) => this._handleSelection(date),
      };

      const picker = new Pikaday(Object.assign(options, this._opts()));
      this._picker = picker;
      if (container) {
        picker.el.addEventListener("change", (event) => {
          if (event.target.matches(".pika-select-year")) {
            this.#syncPickerMonth(picker);
          }
        });
      }
      if (this.scopeKeyboardInput) {
        picker.el.addEventListener("keydown", (event) =>
          handleDayKeyDown(picker, event)
        );
      }
      this.#syncPickerDate(picker, true);
    });
  }

  _loadNativePicker() {
    const picker = this.element.querySelector("input.date-picker");
    picker.onchange = () => this._handleSelection(picker.value);
    picker.hide = () => {
      /* do nothing for native */
    };
    picker.destroy = () => {
      /* do nothing for native */
    };
    this._picker = picker;
  }

  _handleSelection(value) {
    const formattedDate = moment(value).format(DATE_FORMAT);

    if (!this.element || this.isDestroying) {
      return;
    }

    if (this.onSelect) {
      this.onSelect(formattedDate);
    }
  }

  @on("willDestroyElement")
  _destroy() {
    if (this._picker) {
      this._picker.destroy();
      this._picker = null;
    }
  }

  /** @returns {{ defaultDate?: Date | string | null, setDefaultDate?: boolean, minDate?: Date | null, maxDate?: Date | null } | null} */
  _opts() {
    return null;
  }

  <template>
    <Input
      autocomplete="off"
      class="date-picker"
      placeholder={{this.placeholder}}
      ...attributes
      @type={{this.inputType}}
      @value={{this.value}}
    />
  </template>
}
