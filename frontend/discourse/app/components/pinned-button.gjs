import Component from "@glimmer/component";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import PinnedOptions from "discourse/components/pinned-options";
import { i18n } from "discourse-i18n";

export default class PinnedButton extends Component {
  @service capabilities;
  @service siteSettings;

  get reasonText() {
    const pinnedGlobally = this.args.topic?.pinned_globally;
    const pinned = this.args.pinned;
    const globally = pinnedGlobally ? "_globally" : "";
    const pinnedKey = pinned ? `pinned${globally}` : "unpinned";
    const key = `topic_statuses.${pinnedKey}.help`;
    return i18n(key);
  }

  get showFullTitle() {
    // The old trigger hides its label on small screens with CSS.
    return (
      !this.siteSettings.enable_new_select_controls ||
      this.capabilities.viewport.sm
    );
  }

  get isHidden() {
    const pinned = this.args.pinned;
    const deleted = this.args.topic?.deleted;
    const unpinned = this.args.topic?.unpinned;
    return deleted || (!pinned && !unpinned);
  }

  <template>
    {{#unless this.isHidden}}
      <div class="pinned-button" ...attributes>
        {{#if @appendReason}}
          <p class="reason">
            <PinnedOptions
              @showFullTitle={{this.showFullTitle}}
              @topic={{@topic}}
              @value={{@pinned}}
            />
            <span class="text">{{trustHTML this.reasonText}}</span>
          </p>
        {{else}}
          <PinnedOptions
            @showFullTitle={{this.showFullTitle}}
            @topic={{@topic}}
            @value={{@pinned}}
          />
        {{/if}}
      </div>
    {{/unless}}
  </template>
}
