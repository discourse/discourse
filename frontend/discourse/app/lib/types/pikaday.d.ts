declare module "pikaday" {
  export default class Pikaday {
    constructor(options: object);
    setDate(date: Date | null, preventOnSelect?: boolean): void;
    destroy(): void;
  }
}
