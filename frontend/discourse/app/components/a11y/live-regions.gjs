import Component from "@glimmer/component";
import { service } from "@ember/service";

/**
 * The one live region for screen reader announcements. It stays on the page, and its
 * politeness is set by the message it holds. It has no role, because role="alert" is
 * announced when the page loads, even while empty.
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
