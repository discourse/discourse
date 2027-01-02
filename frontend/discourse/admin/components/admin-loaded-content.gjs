import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { extractError, popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import { i18n } from "discourse-i18n";

/**
 * A page that loads its own data instead of getting it from a route: a
 * spinner, then the block. When it can't load, it says why and offers to try
 * again; when a later reload fails, the page stays and a dialog says so.
 *
 * @param {() => Promise} load - loads the data; it lets errors through
 * @param {any} loaded - the data; the block shows once there is any
 *
 * The block is given `reload`, for changes the page makes.
 */
export default class AdminLoadedContent extends Component {
  @service adminFeatureToggles;

  @tracked error = null;

  constructor() {
    super(...arguments);
    this.load();
  }

  // In JS, as a template takes an empty list for false.
  get isLoading() {
    return !this.args.loaded;
  }

  @action
  async load() {
    this.error = null;
    try {
      await this.args.load();
    } catch (error) {
      if (this.isDestroying) {
        return;
      }
      if (this.args.loaded) {
        popupAjaxError(error);
      } else {
        this.error = extractError(error);
      }
    }
  }

  @action
  retry() {
    this.adminFeatureToggles.retry();
    return this.load();
  }

  <template>
    {{#if this.error}}
      <DEmptyState
        class="admin-load-error"
        role="alert"
        @body={{this.error}}
        @ctaAction={{this.retry}}
        @ctaLabel={{i18n "admin.new_navigation.load_error.retry"}}
        @icon="triangle-exclamation"
        @identifier="admin-load-error"
        @title={{i18n "admin.new_navigation.load_error.title"}}
      />
    {{else}}
      <DConditionalLoadingSpinner @condition={{this.isLoading}}>
        {{yield this.load}}
      </DConditionalLoadingSpinner>
    {{/if}}
  </template>
}
