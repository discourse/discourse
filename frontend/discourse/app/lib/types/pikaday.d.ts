declare module "pikaday" {
  export default class Pikaday {
    el: HTMLElement;
    calendars: { year: number; month: number }[];
    constructor(options: object);
    getDate(): Date | null;
    setDate(date: Date | null, preventOnSelect?: boolean): void;
    setMinDate(date: Date | null): void;
    setMaxDate(date: Date | null): void;
    gotoDate(date: Date): void;
    prevMonth(): void;
    nextMonth(): void;
    show(): void;
    hide(): void;
    isVisible(): boolean;
    destroy(): void;
  }
}
