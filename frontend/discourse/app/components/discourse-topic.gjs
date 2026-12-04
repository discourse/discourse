import Component from "@glimmer/component";
import { getOwner } from "@ember/owner";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import helperFn from "discourse/helpers/helper-fn";
import ClickTrack from "discourse/lib/click-track";
import { bind } from "discourse/lib/decorators";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";

export default class DiscourseTopic extends Component {
  @service appEvents;
  @service scrollManager;

  setup = modifier((element) => {
    this.#inDOM = true;
    this.scrollManager.bindScrolling(this);
    window.addEventListener("resize", this.scrolled);
    element.addEventListener("click", this._trackLinkClick);

    return () => {
      this.#inDOM = false;
      this.scrollManager.unbindScrolling(this);
      window.removeEventListener("resize", this.scrolled);
      element.removeEventListener("click", this._trackLinkClick);
    };
  });

  enteredTopic = helperFn(() => {
    const { enteredAt } = this.args;
    if (enteredAt && enteredAt !== this.#lastEnteredAt) {
      this.#lastEnteredAt = enteredAt;
      schedule("afterRender", this.scrolled);
    }
  });

  #inDOM = false;
  #lastEnteredAt = this.args.enteredAt;

  constructor() {
    super(...arguments);
    this.appEvents.on("discourse:focus-changed", this, "gotFocus");
  }

  willDestroy() {
    super.willDestroy(...arguments);

    // this happens after route exit, stuff could have trickled in
    this.appEvents.off("discourse:focus-changed", this, "gotFocus");
  }

  gotFocus(hasFocus) {
    if (hasFocus) {
      this.scrolled();
    }
  }

  // The user has scrolled the window, or it is finished rendering and ready for processing.
  @bind
  scrolled() {
    if (this.isDestroying || !this.#inDOM) {
      return;
    }

    const offset = window.pageYOffset || document.documentElement.scrollTop;
    this.args.setHasScrolled?.(offset > 0);

    // Trigger a scrolled event
    this.appEvents.trigger("topic:scrolled", offset);
  }

  @bind
  _trackLinkClick(event) {
    if (event.target.closest(".cooked a, a.track-link")) {
      ClickTrack.trackClick(event, getOwner(this));
    }
  }

  <template>
    {{this.enteredTopic}}
    <div
      class={{dConcatClass
        (if @multiSelect "multi-select")
        @topic.archetype
        (if @topic.is_warning "is-warning")
        (if @topic.category.read_restricted "read_restricted")
        (if @topic.deleted "deleted-topic")
      }}
      ...attributes
      {{this.setup}}
    >
      {{yield}}
    </div>
  </template>
}
