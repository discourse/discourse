import type Pikaday from "pikaday";
import { i18n } from "discourse-i18n";

/** Legacy global supplied by the application, without introducing a module import. */
declare const moment: typeof import("moment");

const DAY_OFFSETS = new Map([
  ["ArrowLeft", -1],
  ["ArrowRight", 1],
  ["ArrowUp", -7],
  ["ArrowDown", 7],
]);

/** Options shared by every Pikaday calendar. */
export function basePikadayOptions() {
  return {
    firstDay: 1,
    // Pikaday's document-wide handler edits the date from keys pressed
    // anywhere on the page.
    keyboardInput: false,
    i18n: {
      previousMonth: i18n("dates.previous_month"),
      nextMonth: i18n("dates.next_month"),
      months: moment.months(),
      weekdays: moment.weekdays(),
      weekdaysShort: moment.weekdaysMin(),
    },
  };
}

/** The local date a Pikaday day button stands for. */
export function dayButtonDate(button: HTMLElement) {
  const { pikaYear, pikaMonth, pikaDay } = button.dataset;
  return new Date(Number(pikaYear), Number(pikaMonth), Number(pikaDay));
}

/** Moves the selection with the arrow keys while a day button has focus. */
export function handleDayKeyDown(
  picker: Pick<Pikaday, "el" | "setDate">,
  event: KeyboardEvent
) {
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
