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

export function dayButtonDate(button) {
  const { pikaYear, pikaMonth, pikaDay } = button.dataset;
  return new Date(pikaYear, pikaMonth, pikaDay);
}

export function handleDayKeyDown(picker, event) {
  const offset = DAY_OFFSETS.get(event.key);
  if (!offset || !event.target.matches("td:not(.is-disabled) > .pika-day")) {
    return;
  }

  event.preventDefault();
  const date = dayButtonDate(event.target);
  date.setDate(date.getDate() + offset);
  picker.setDate(date);
  // Redrawing replaces the focused button
  picker.el.querySelector("td.is-selected > .pika-day")?.focus();
}

// Pikaday only reacts to mousedown, which keyboard activation doesn't fire
function handleKeyboardClick(picker, event) {
  const { target } = event;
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

  picker.el.querySelector(focusSelector)?.focus();
}

@classNames("date-picker-wrapper")
export default class DDatePicker extends Component {
  /** @type {import("moment").Moment | Date | string | null | undefined} */
  value = null;

  /** @type {Date | null | undefined} */
  minDate = null;

  /** @type {Date | null | undefined} */
  maxDate = null;

  #appliedBounds = null;

  /** @type {{ el: HTMLElement, getDate: () => Date | null, setDate: (date: Date | string | null, preventOnSelect?: boolean) => void, setMinDate: (date: Date | null) => void, setMaxDate: (date: Date | null) => void, prevMonth: () => void, nextMonth: () => void, destroy: () => void } | (HTMLInputElement & { hide: () => void, destroy: () => void }) | null} */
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

    if (!this.containerId || this.site.mobileView || !this._picker) {
      return;
    }

    this.#syncBounds(this._picker);
    this.#syncSelection(this._picker);
  }

  // Redrawing on every update would drop the focus from the day buttons
  #syncBounds(picker) {
    const bounds = `${this.minDate?.getTime()}-${this.maxDate?.getTime()}`;
    if (bounds === this.#appliedBounds) {
      return;
    }

    this.#appliedBounds = bounds;
    // Pikaday resets the passed dates to the start of the day
    picker.setMinDate(this.minDate && new Date(this.minDate));
    picker.setMaxDate(this.maxDate && new Date(this.maxDate));
  }

  #exceededBound(date) {
    if (this.minDate && date.isBefore(this.minDate, "day")) {
      return this.minDate;
    }
    if (this.maxDate && date.isAfter(this.maxDate, "day")) {
      return this.maxDate;
    }
  }

  #syncSelection(picker) {
    const date = this.value ? moment(this.value) : null;
    // An inline picker would highlight the nearest bound instead
    const outOfRange = this.containerId && date && this.#exceededBound(date);
    const selection = outOfRange ? null : (date?.toDate() ?? null);

    if (selection?.toDateString() !== picker.getDate()?.toDateString()) {
      picker.setDate(selection, true);
    }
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
        // Arrow keys on the document would edit an always-visible picker
        keyboardInput: !container,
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
        this.#syncBounds(picker);
        picker.el.addEventListener("keydown", (event) =>
          handleDayKeyDown(picker, event)
        );
        picker.el.addEventListener("click", (event) =>
          handleKeyboardClick(picker, event)
        );
      }
      this.#syncSelection(picker);

      // Pikaday opens on today's month even if it has no selectable days
      const opened = this.value ? moment(this.value) : moment();
      const bound =
        container && !picker.getDate() && this.#exceededBound(opened);
      if (bound) {
        picker.gotoDate(bound);
      }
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
