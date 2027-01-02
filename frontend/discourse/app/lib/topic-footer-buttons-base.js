import Component from "@glimmer/component";
import { get, set } from "@ember/object";
import { service } from "@ember/service";
import deprecated from "discourse/lib/deprecated";

function deprecateAccessor(name) {
  deprecated(
    `\`this.${name}()\` is deprecated in topic footer button and dropdown callbacks. Use the property directly, e.g. \`this.topic.id\`, and list values that can change in \`dependentKeys\`.`,
    { id: "discourse.topic-footer-button-get-set", since: "2026.12" }
  );
}

// Callbacks passed to `registerTopicFooterButton` and `registerTopicFooterDropdown`
// run with the component as `this`, so these members are public API.
export default class TopicFooterButtonsBase extends Component {
  /* eslint-disable discourse/no-unused-services */
  @service currentUser;
  @service site;
  @service siteSettings;
  /* eslint-enable discourse/no-unused-services */

  get topic() {
    return this.args.topic;
  }

  get(path) {
    deprecateAccessor("get");
    return get(this, path);
  }

  set(path, value) {
    deprecateAccessor("set");
    return set(this, path, value);
  }
}
