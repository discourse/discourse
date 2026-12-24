import Component from "@glimmer/component";
import { service } from "@ember/service";
import bodyClass from "discourse/helpers/body-class";
import { getState, inDocSimpleMode } from "../lib/simple-mode.js";

// Rendered at the topic level because the first post, which renders the
// toggle, may not be loaded or may be cloaked.
export default class DocSimpleModeBodyClass extends Component {
  @service siteSettings;

  get topic() {
    return this.args.outletArgs.model;
  }

  get isSimpleMode() {
    return inDocSimpleMode(this.siteSettings, this.topic?.category);
  }

  get commentsVisible() {
    return getState(this.topic.postStream).expanded ?? false;
  }

  <template>
    {{#if this.isSimpleMode}}
      {{bodyClass
        "doc-simple-mode"
        (unless this.commentsVisible "doc-simple-mode--collapsed")
      }}
    {{/if}}
  </template>
}
