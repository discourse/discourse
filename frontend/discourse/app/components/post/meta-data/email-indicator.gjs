import Component from "@glimmer/component";
import { service } from "@ember/service";
import DButton from "discourse/ui-kit/d-button";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

export default class PostMetaDataEmailIndicator extends Component {
  @service currentUser;

  get canViewRawEmail() {
    return this.currentUser?.can_view_raw_email;
  }

  get icon() {
    return this.args.post.is_auto_generated ? "envelope" : "far-envelope";
  }

  get title() {
    return this.args.post.is_auto_generated
      ? i18n("post.via_auto_generated_email")
      : i18n("post.via_email");
  }

  <template>
    {{#if this.canViewRawEmail}}
      <DButton
        aria-haspopup="dialog"
        class="post-info via-email raw-email btn-flat"
        @action={{@showRawEmail}}
        @ariaLabel="raw_email.view"
        @icon={{this.icon}}
        @translatedTitle={{this.title}}
      />
    {{else}}
      <span class="post-info via-email" title={{this.title}}>
        {{dIcon this.icon}}
      </span>
    {{/if}}
  </template>
}
