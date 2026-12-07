import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import moment from "moment";
import { ajax } from "discourse/lib/ajax";
import { extractError, isRateLimitError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import { i18n } from "discourse-i18n";
import formatEventForCalendar from "../lib/format-event-for-calendar.js";
import DiscoursePostEventEvent from "../models/discourse-post-event-event.js";
import FullCalendar from "./full-calendar.gjs";

const PageError = <template>
  <div class="upcoming-events-agenda__error">
    <p role="alert">{{@message}}</p>
    <DButton
      class="btn-link"
      @action={{@retry}}
      @label="discourse_post_event.upcoming_events_list.try_again"
    />
  </div>
</template>;

export default class UpcomingEventsAgenda extends Component {
  @service a11y;
  @service currentUser;
  @service siteSettings;

  @tracked events = [];
  @tracked error = null;
  @tracked hasEarlier = false;
  @tracked hasLater = false;
  @tracked hasLoaded = false;
  @tracked loading = null;

  #anchor;
  #busy = false;
  #calendar;
  #cursors = {};
  #generation = 0;
  #range;
  #retryDirection = "later";
  #retryInitial = false;

  willDestroy() {
    this.#generation++;
    super.willDestroy(...arguments);
  }

  get hasLaterError() {
    return (
      this.error && !this.#retryInitial && this.#retryDirection === "later"
    );
  }

  get #timezone() {
    return this.currentUser?.user_option?.timezone || moment.tz.guess();
  }

  @action
  loadEvents() {
    return this.events;
  }

  @action
  onEventDidMount(element, event) {
    element.dataset.occurrenceId = event.id;
  }

  @action
  onDatesChange(info) {
    this.#calendar = info.view.calendar;
    if (info.view.type === "listYear" && this.#range?.after !== info.startStr) {
      this.#range = { after: info.startStr, before: info.endStr };
      const today = moment().tz(this.#timezone).startOf("day");
      this.#anchor = today.isBetween(info.start, info.end, undefined, "[)")
        ? today.format()
        : info.startStr;
      this.reset();
    }
    this.args.onDatesChange?.(info);
  }

  @action
  reset() {
    if (!this.#range) {
      return;
    }
    this.#generation++;
    this.#busy = false;
    this.#cursors = {};
    this.events = [];
    this.hasEarlier = false;
    this.hasLater = false;
    this.hasLoaded = false;
    this.#load("later", true);
  }

  @action
  retry() {
    return this.#load(this.#retryDirection, this.#retryInitial);
  }

  @action
  showEarlier() {
    if (this.hasEarlier) {
      return this.#load("earlier");
    }
  }

  @action
  showLater() {
    if (this.hasLater) {
      return this.#load("later");
    }
  }

  async #load(direction, initial = false) {
    if (this.#busy) {
      return;
    }
    this.#busy = true;
    const generation = this.#generation;
    const cursor = this.#cursors[direction];
    const region = this.#calendar.el.closest(".upcoming-events-agenda");
    const hadFocus =
      region.contains(document.activeElement) &&
      document.activeElement.matches("button");
    this.loading = direction;
    this.#retryDirection = direction;
    this.#retryInitial = initial;
    this.error = null;
    try {
      const result = await ajax("/discourse-post-event/events/agenda", {
        data: {
          ...this.#range,
          anchor: this.#anchor,
          timezone: this.#timezone,
          direction,
          cursor_time: cursor?.time,
          cursor_id: cursor?.id,
          category_id: this.args.categoryId,
          include_subcategories: this.args.includeSubcategories,
          attending_user: this.args.mine
            ? this.currentUser?.username
            : undefined,
        },
      });
      if (generation !== this.#generation) {
        return;
      }

      const events = new Map(this.events.map((event) => [event.id, event]));
      for (const event of result.events) {
        for (const occurrence of event.occurrences) {
          const id = `${event.id}-${occurrence.starts_at}`;
          events.set(id, {
            ...formatEventForCalendar(
              DiscoursePostEventEvent.create({ ...event, ...occurrence }),
              this.siteSettings.map_events_to_color,
              this.currentUser?.user_option?.timezone
            ),
            id,
          });
        }
      }
      const added = events.size - this.events.length;
      const firstRow =
        direction === "earlier" && added > 0
          ? this.#calendar.el.querySelector("[data-occurrence-id]")
          : null;
      const anchorId = firstRow?.dataset.occurrenceId;
      const previousTop = firstRow?.getBoundingClientRect().top;
      this.events = [...events.values()];
      this.hasLoaded = true;
      if (!initial) {
        const key = added ? "loaded" : "no_more";
        this.a11y.announce(
          i18n(
            `discourse_post_event.upcoming_events.agenda.${key}_${direction}`,
            { count: added }
          ),
          "polite"
        );
      }
      this.#cursors[direction] = result.next_cursor;
      if (initial || direction === "earlier") {
        this.hasEarlier = result.has_earlier;
      }
      if (initial || direction === "later") {
        this.hasLater = result.has_later;
      }

      if (anchorId) {
        requestAnimationFrame(() => {
          if (generation === this.#generation) {
            const anchor = this.#calendar?.el.querySelector(
              `[data-occurrence-id="${CSS.escape(anchorId)}"]`
            );
            if (anchor) {
              window.scrollBy(
                0,
                anchor.getBoundingClientRect().top - previousTop
              );
            }
          }
        });
      }
    } catch (error) {
      if (generation === this.#generation) {
        this.error = isRateLimitError(error)
          ? extractError(error)
          : i18n("discourse_post_event.upcoming_events_list.error");
      }
    } finally {
      if (generation === this.#generation) {
        this.#busy = false;
        this.loading = null;
        if (hadFocus) {
          schedule("afterRender", () => {
            if (
              generation === this.#generation &&
              document.activeElement === document.body
            ) {
              const target =
                region.querySelector("[role=alert] + button") ||
                region.querySelector(`.upcoming-events-agenda__${direction}`) ||
                region;
              target.focus({ preventScroll: true });
            }
          });
        }
      }
    }
  }

  <template>
    <div
      aria-busy={{if this.loading "true"}}
      aria-label={{i18n "discourse_post_event.upcoming_events.title"}}
      class="upcoming-events-agenda {{if this.hasLoaded 'has-loaded'}}"
      role="region"
      tabindex="-1"
      ...attributes
      {{didUpdate this.reset @categoryId @includeSubcategories @mine}}
    >
      <FullCalendar
        @centerHeaderToolbar={{@centerHeaderToolbar}}
        @customButtons={{@customButtons}}
        @events={{this.events}}
        @height="auto"
        @initialDate={{@initialDate}}
        @initialView="listYear"
        @leftHeaderToolbar={{@leftHeaderToolbar}}
        @onDatesChange={{this.onDatesChange}}
        @onEventDidMount={{this.onEventDidMount}}
        @onLoadEvents={{this.loadEvents}}
        @rightHeaderToolbar={{@rightHeaderToolbar}}
      >
        <:beforeEvents>
          {{#unless (or this.hasLoaded this.error)}}
            <DConditionalLoadingSpinner @condition={{true}} />
          {{/unless}}
          {{#if (and this.error (not this.hasLaterError))}}
            <PageError @message={{this.error}} @retry={{this.retry}} />
          {{/if}}
          {{#if this.hasEarlier}}
            <div class="upcoming-events-agenda__pagination">
              <DButton
                class="upcoming-events-agenda__earlier btn-default"
                @action={{this.showEarlier}}
                @disabled={{this.loading}}
                @icon="chevron-up"
                @isLoading={{eq this.loading "earlier"}}
                @label="discourse_post_event.upcoming_events.agenda.show_earlier"
              />
            </div>
          {{/if}}
        </:beforeEvents>
      </FullCalendar>
      {{#if this.hasLaterError}}
        <PageError @message={{this.error}} @retry={{this.retry}} />
      {{/if}}
      {{#if this.hasLater}}
        <div class="upcoming-events-agenda__pagination">
          <DButton
            class="upcoming-events-agenda__later btn-default"
            @action={{this.showLater}}
            @disabled={{this.loading}}
            @icon="chevron-down"
            @isLoading={{eq this.loading "later"}}
            @label="discourse_post_event.upcoming_events.agenda.show_later"
          />
        </div>
      {{/if}}
    </div>
  </template>
}
