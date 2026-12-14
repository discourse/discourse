declare module "pikaday" {
  export default class Pikaday {
    el: HTMLElement;
    constructor(options: object);
    getDate(): Date | null;
    setDate(date: Date | null, preventOnSelect?: boolean): void;
    setMinDate(date: Date | null): void;
    show(): void;
    hide(): void;
    destroy(): void;
  }
}
