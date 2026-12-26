import { tracked } from "@glimmer/tracking";
import Service from "@ember/service";

/**
 * Lets the content under a page header put its actions in that header: the
 * header registers an element, and a `DPageSubheader` renders into it.
 */
export default class PageHeaderActions extends Service {
  /** Where the actions render, or null when the header doesn't take them. */
  @tracked slot: HTMLElement | null = null;
}
