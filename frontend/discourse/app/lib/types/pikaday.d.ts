declare module "pikaday" {
  export default class Pikaday {
    el: HTMLElement;
    constructor(options: object);
    setDate(date: Date | null, preventOnSelect?: boolean): void;
    setMinDate(date: Date | null): void;
    destroy(): void;
  }
}
