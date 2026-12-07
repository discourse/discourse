import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { on } from "@ember/modifier";
import { action, get } from "@ember/object";
import { scheduleOnce } from "@ember/runloop";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import PluginOutlet from "discourse/components/plugin-outlet";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";

export default class TopicProgress extends Component {
  @service appEvents;
  @service mobileTabBar;
  @service site;

  /** @type {number | null} */
  @tracked progressPosition = null;

  /**
   * Written straight to the element: the fill moves on every scroll event,
   * and a tracked value would re-validate the whole page each time.
   */
  syncProgressWidth = modifier((element) => {
    this.#progressElement = element;
    this.#writeProgressWidth();

    return () => {
      if (this.#progressElement === element) {
        this.#progressElement = null;
      }
    };
  });

  /** @type {HTMLElement | null} */
  #progressElement = null;

  /** @type {number | string} */
  #streamPercentage = 0;

  constructor() {
    super(...arguments);

    this.appEvents.on("topic:current-post-scrolled", this, this.#topicScrolled);

    if (this.args.prevEvent) {
      scheduleOnce(
        "afterRender",
        this,
        this.#topicScrolled,
        this.args.prevEvent
      );
    }
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.appEvents.off(
      "topic:current-post-scrolled",
      this,
      this.#topicScrolled
    );
  }

  get topic() {
    return this.args.topic;
  }

  get postStream() {
    return this.topic?.postStream;
  }

  get showNavigation() {
    return this.args.showNavigation ?? true;
  }

  get hideProgress() {
    const hideOnShortStream =
      this.site.desktopView && this.postStream?.filteredPostsCount < 2;
    return (
      !this.postStream?.loaded ||
      !get(this, "topic.currentPost") ||
      hideOnShortStream
    );
  }

  get showBackButton() {
    const lastReadPostId = get(this, "topic.last_read_post_id");
    if (!lastReadPostId) {
      return;
    }

    const readPos = this.postStream.progressIndexOfPostId({
      id: lastReadPostId,
      post_number: this.topic.last_read_post_number,
    });

    return (
      readPos < this.postStream.filteredPostsCount &&
      readPos > this.progressPosition + 1
    );
  }

  // The tab bar's markup is limited to sites trying it, so themes styling the
  // progress elsewhere keep working
  get ariaRole() {
    return this.mobileTabBar.enabled &&
      this.showNavigation &&
      (!this.hideProgress || this.showBackButton)
      ? "navigation"
      : null;
  }

  get ariaLabel() {
    return this.ariaRole ? i18n("topic.progress.title") : null;
  }

  get progressLabel() {
    const total = this.postStream?.filteredPostsCount;
    if (!this.progressPosition || !total) {
      return i18n("topic.progress.title");
    }

    return i18n("topic.progress.position", {
      current: this.progressPosition,
      total,
    });
  }

  @action
  click(event) {
    if (!this.mobileTabBar.enabled && event.target.closest("#topic-progress")) {
      this.args.onExpandToggle?.();
    }
  }

  @action
  goBack() {
    this.args.jumpToPost(this.topic.last_read_post_number);
  }

  #writeProgressWidth() {
    this.#progressElement?.style.setProperty(
      "--progress-bg-width",
      `${this.#streamPercentage}%`
    );
  }

  #topicScrolled(event) {
    const docked = this.args.docked && !this.mobileTabBar.enabled;

    this.progressPosition = docked
      ? this.postStream?.filteredPostsCount
      : event.postIndex;

    const percentage = docked ? 100 : (event.percent * 100).toFixed(2);
    if (this.#streamPercentage !== percentage) {
      this.#streamPercentage = percentage;
      this.#writeProgressWidth();
    }
  }

  <template>
    {{! eslint-disable-next-line ember/template-no-invalid-interactive }}
    <div
      ...attributes
      aria-label={{this.ariaLabel}}
      class={{if @docked "docked"}}
      id="topic-progress-wrapper"
      role={{this.ariaRole}}
      {{on "click" this.click}}
    >
      {{#unless this.hideProgress}}
        {{yield}}
      {{/unless}}

      {{#if this.mobileTabBar.enabled}}
        {{#if this.showNavigation}}
          {{#if this.showBackButton}}
            <div class="progress-back-container">
              <DButton
                class={{dConcatClass
                  "btn-small progress-back"
                  (if @footerSlot "btn-default" "btn-primary")
                }}
                @action={{this.goBack}}
                @ariaLabel={{if @footerSlot "topic.timeline.back"}}
                @icon="arrow-down"
                @label={{unless @footerSlot "topic.timeline.back"}}
                @title="topic.timeline.back_description"
              />
            </div>
          {{/if}}

          <DButton
            class="btn-transparent {{if this.hideProgress 'hidden'}}"
            id="topic-progress"
            @action={{@onExpandToggle}}
            @title="topic.progress.title"
            @translatedAriaLabel={{this.progressLabel}}
            {{this.syncProgressWidth}}
          >
            <span class="nums">
              <span>{{this.progressPosition}}</span>
              <span>/</span>
              <span>{{this.postStream.filteredPostsCount}}</span>
            </span>
            <span class="bg"></span>
          </DButton>
        {{/if}}
      {{else}}
        {{#if this.showBackButton}}
          <div class="progress-back-container">
            <DButton
              class="btn-primary btn-small progress-back"
              @action={{this.goBack}}
              @icon="arrow-down"
              @label="topic.timeline.back"
            />
          </div>
        {{/if}}

        <nav
          aria-label={{i18n "topic.progress.title"}}
          class={{if this.hideProgress "hidden"}}
          id="topic-progress"
          title={{i18n "topic.progress.title"}}
          {{this.syncProgressWidth}}
        >
          <div class="nums">
            <span>{{this.progressPosition}}</span>
            <span>/</span>
            <span>{{this.postStream.filteredPostsCount}}</span>
          </div>
          <div class="bg"></div>
        </nav>
      {{/if}}

      <PluginOutlet @connectorTagName="div" @name="after-topic-progress" />
    </div>
  </template>
}
