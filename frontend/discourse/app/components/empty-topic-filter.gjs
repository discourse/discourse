import Component from "@glimmer/component";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { modifier } from "ember-modifier";
import SvgDocumentsCheckmark from "discourse/components/svg/documents-checkmark";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import dBasePath from "discourse/ui-kit/helpers/d-base-path";
import { i18n } from "discourse-i18n";

export default class EmptyTopicFilter extends Component {
  @service a11y;
  @service currentUser;

  // An empty list is otherwise only seen, so its message is read out too.
  announce = modifier(() => {
    this.a11y.announce(this.educationText, "polite");
  });

  get educationText() {
    if (this.args.unreadFilter) {
      return i18n("topics.none.education.unread");
    } else if (this.args.newFilter) {
      if (this.currentUser.unified_new_enabled) {
        return i18n("topics.none.education.unified_new");
      } else {
        return i18n("topics.none.education.new");
      }
    } else {
      return i18n("topics.none.education.generic");
    }
  }

  /** @returns {{ action: (() => void) | null, label: string }} */
  get ctaLabelWithAction() {
    if (this.currentUser.unified_new_enabled) {
      if (this.args.newListSubset === "topics") {
        if (this.args.trackingCounts.newReplies > 0) {
          return {
            action: () => this.args.changeNewListSubset("replies"),
            label: i18n("topic.browse_new_replies"),
          };
        } else {
          return { action: null, label: i18n("topic.browse_latest_topics") };
        }
      }

      if (this.args.newListSubset === "replies") {
        if (this.args.trackingCounts.newTopics > 0) {
          return {
            action: () => this.args.changeNewListSubset("topics"),
            label: i18n("topic.browse_new_topics"),
          };
        } else {
          return { action: null, label: i18n("topic.browse_latest_topics") };
        }
      }
    }

    return { action: null, label: i18n("topic.browse_latest_topics") };
  }

  get ctaRoute() {
    if (
      this.currentUser.unified_new_enabled &&
      this.ctaLabelWithAction.action
    ) {
      return;
    }

    return "discovery.latest";
  }

  get tipText() {
    if (this.args.unreadFilter || this.args.newFilter) {
      return i18n("topics.none.education.topic_tracking_preferences", {
        basePath: dBasePath(),
      });
    }
    return "";
  }

  <template>
    <DEmptyState
      @ctaAction={{this.ctaLabelWithAction.action}}
      @ctaLabel={{this.ctaLabelWithAction.label}}
      @ctaRoute={{this.ctaRoute}}
      @identifier="empty-topic-filter"
      @svgContent={{SvgDocumentsCheckmark}}
      @tipIcon="circle-info"
      @tipText={{trustHTML this.tipText}}
      @title={{this.educationText}}
      {{this.announce}}
    />
  </template>
}
