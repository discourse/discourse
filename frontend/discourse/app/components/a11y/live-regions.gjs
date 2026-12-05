import Component from "@glimmer/component";
import { service } from "@ember/service";

/**
 * The one live region for screen reader announcements. It stays on the page, because a
 * live region added together with its text is not read.
 *
 * Its aria-live is set with each message, polite or assertive, instead of keeping one
 * region of each kind. The a11y service spaces every change so each reaches the screen
 * reader on its own, and that only holds within one region: two regions would change
 * independently, in the same updates. A screen reader applies the politeness a region has
 * when its text changes, so switching it in the same update as the text is enough.
 *
 * It has no role. A region with role="alert" is announced as soon as it is on the page,
 * even while it is empty, so screen readers said "alert", with nothing after it, when
 * Discourse first loaded.
 */
export default class A11yLiveRegions extends Component {
  @service a11y;

  <template>
    <div
      aria-atomic="true"
      aria-live={{this.a11y.liveRegionLevel}}
      class="sr-only"
      id="a11y-announcements"
    >{{this.a11y.liveRegionText}}</div>
  </template>
}
