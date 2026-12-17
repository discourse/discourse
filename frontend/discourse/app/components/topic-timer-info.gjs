import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { cancel, next } from "@ember/runloop";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { DELETE_REPLIES_TYPE } from "discourse/components/modal/edit-topic-timer";
import { isTesting } from "discourse/lib/environment";
import { iconHTML } from "discourse/lib/icon-library";
import discourseLater from "discourse/lib/later";
import { resettableTracked } from "discourse/lib/tracked-tools";
import Category from "discourse/models/category";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

export default class TopicTimerInfo extends Component {
  @service currentUser;

  @resettableTracked executeAt = this.args.executeAt;
  clockIcon = trustHTML(`${iconHTML("far-clock")}`);

  trashLabel = i18n("post.controls.remove_timer");
  #state = { title: null, notice: null, showTopicTimer: null };

  @tracked _rerenders = 0;

  /** @type {import("@ember/runloop").Timer | null} */
  _delayedRerender = null;

  willDestroy() {
    super.willDestroy(...arguments);
    if (this._delayedRerender) {
      cancel(this._delayedRerender);
    }
  }

  // renderTopicTimer's early returns keep the previous state
  @cached
  get timerState() {
    void this._rerenders;
    this.renderTopicTimer();
    return this.#state;
  }

  get title() {
    return this.timerState.title;
  }

  get notice() {
    return this.timerState.notice;
  }

  get showTopicTimer() {
    return this.timerState.showTopicTimer;
  }

  get canModifyTimer() {
    return this.currentUser?.get("canSetTopicTimer");
  }

  get showTrashCan() {
    return this.canModifyTimer && this.args.removeTopicTimer;
  }

  get showEdit() {
    return this.canModifyTimer && this.args.showTopicTimerModal;
  }

  additionalOpts() {
    return {};
  }

  renderTopicTimer() {
    const isDeleteRepliesType = this.args.statusType === DELETE_REPLIES_TYPE;

    if (
      !isDeleteRepliesType &&
      !this.args.basedOnLastPost &&
      (!this.executeAt || this.executeAt < moment())
    ) {
      this.#state = { ...this.#state, showTopicTimer: null };
      return;
    }

    if (this.isDestroying) {
      return;
    }

    const topicStatus = this.args.topicClosed ? "close" : "open";
    const topicStatusKnown = this.args.topicClosed !== undefined;
    const topicStatusUpdate = this.args.statusUpdate !== undefined;
    if (topicStatusKnown && topicStatus === this.args.statusType) {
      if (!topicStatusUpdate) {
        return;
      }

      // The topic status has just been toggled, so we can hide the timer info.
      this.#state = { ...this.#state, showTopicTimer: null };
      // The timer has already been removed on the back end. The front end is not aware of the change yet.
      // TODO: next() is a hack, to-be-removed
      if (this.executeAt !== null) {
        next(() => (this.executeAt = null));
      }
      return;
    }

    const statusUpdateAt = moment(this.executeAt);
    const duration = moment.duration(statusUpdateAt - moment());
    const minutesLeft = duration.asMinutes();
    if (minutesLeft > 0 || isDeleteRepliesType || this.args.basedOnLastPost) {
      // We don't want to display a notice before a topic timer time has been set
      if (!this.executeAt) {
        return;
      }

      let durationMinutes = parseInt(this.args.durationMinutes, 10) || 0;

      let options = {
        timeLeft: duration.humanize(true),
        duration: moment
          .duration(durationMinutes, "minutes")
          .humanize({ s: 60, m: 60, h: 24 }),
      };

      const categoryId = this.args.categoryId;
      if (categoryId) {
        const category = Category.findById(categoryId);

        if (category) {
          options = Object.assign(
            {
              categoryName: category.get("slug"),
              categoryUrl: category.get("url"),
            },
            options
          );
        }
      }

      options = Object.assign(options, this.additionalOpts());
      this.#state = {
        title: trustHTML(`${moment(this.executeAt).format("LLLL")}`),
        notice: trustHTML(`${i18n(this._noticeKey(), options)}`),
        showTopicTimer: true,
      };

      // TODO Sam: concerned this can cause a heavy rerender loop
      if (!isTesting()) {
        this._delayedRerender = discourseLater(() => {
          this._rerenders++;
        }, this.rerenderDelay(minutesLeft));
      }
    } else {
      this.#state = { ...this.#state, showTopicTimer: null };
    }
  }

  rerenderDelay(minutesLeft) {
    if (minutesLeft > 2160) {
      return 12 * 60 * 60000;
    } else if (minutesLeft > 1410) {
      return 60 * 60000;
    } else if (minutesLeft > 90) {
      return 30 * 60000;
    } else if (minutesLeft > 2) {
      return 60000;
    }

    return 1000;
  }

  _noticeKey() {
    let statusType = this.args.statusType;
    if (statusType === "silent_close") {
      statusType = "close";
    }
    if (this.args.basedOnLastPost && statusType === "close") {
      statusType = "close_after_last_post";
    }
    if (this.args.basedOnLastPost && statusType === "delete") {
      statusType = "delete_after_last_post";
    }

    return `topic.status_update_notice.auto_${statusType}`;
  }

  <template>
    <div class="topic-timer-info" ...attributes>
      {{#if this.showTopicTimer}}
        <h3 class="topic-timer-heading">
          <span title={{this.title}}>
            {{this.clockIcon}}
            {{this.notice}}
          </span>
          <div class="topic-timer-modify">
            {{#if this.showEdit}}
              <DButton
                class="topic-timer-edit no-text"
                @action={{@showTopicTimerModal}}
                @icon="pencil"
                @title="post.controls.edit_timer"
              />
            {{/if}}
            {{#if this.showTrashCan}}
              <DButton
                class="topic-timer-remove no-text"
                @action={{@removeTopicTimer}}
                @icon="trash-can"
                @title="post.controls.remove_timer"
              />
            {{/if}}
          </div>
        </h3>
      {{/if}}
    </div>
  </template>
}
