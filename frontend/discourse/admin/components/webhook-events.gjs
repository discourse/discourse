import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action, computed } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import willDestroy from "@ember/render-modifiers/modifiers/will-destroy";
import { service } from "@ember/service";
import WebhookEvent from "discourse/admin/components/webhook-event";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { bind } from "discourse/lib/decorators";
import { autoTrackedArray } from "discourse/lib/tracked-tools";
import ComboBox from "discourse/select-kit/components/combo-box";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DCountI18n from "discourse/ui-kit/d-count-i18n";
import DLoadMore from "discourse/ui-kit/d-load-more";
import { i18n } from "discourse-i18n";

export default class WebhookEvents extends Component {
  @service messageBus;
  @service store;
  @service dialog;

  @tracked events = [];
  @tracked pingEnabled = true;
  @tracked redeliverEnabled = true;
  @autoTrackedArray incomingEventIds = [];

  constructor() {
    super(...arguments);
    this.loadEvents();
  }

  @computed("incomingEventIds.length")
  get incomingCount() {
    return this.incomingEventIds?.length;
  }

  @computed("incomingCount")
  get hasIncoming() {
    return this.incomingCount > 0;
  }

  get failedEventIds() {
    return this.events.content
      .filter(
        (event) =>
          (event.status < 200 || event.status > 299) && event.status !== 0
      )
      .map((event) => event.id);
  }

  get statuses() {
    return [
      {
        id: "successful",
        name: i18n("admin.web_hooks.events.filter_status.successful"),
      },
      {
        id: "failed",
        name: i18n("admin.web_hooks.events.filter_status.failed"),
      },
    ];
  }

  async loadEvents() {
    this.loading = true;

    try {
      this.events = await this.store.findAll("web-hook-event", {
        webhookId: this.args.webhookId,
        status: this.args.status,
      });
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.loading = false;
    }

    this.redeliverEnabled = this.failedEventIds.length;
  }

  @bind
  reloadEvents() {
    if (this.loading) {
      return;
    }

    this.loadEvents();
  }

  @bind
  subscribe() {
    const channel = `/web_hook_events/${this.args.webhookId}`;
    this.messageBus.subscribe(channel, this._addIncoming);
  }

  @bind
  unsubscribe() {
    this.messageBus.unsubscribe("/web_hook_events/*", this._addIncoming);
  }

  @action
  async showInserted(event) {
    event?.preventDefault();

    const path = `/admin/api/web_hooks/${this.args.webhookId}/events/bulk`;
    const data = await ajax(path, {
      data: { ids: this.incomingEventIds },
    });

    const objects = data.map((webhookEvent) =>
      this.store.createRecord("web-hook-event", webhookEvent)
    );
    this.events.content.unshift(...objects);
    this.incomingEventIds = [];
  }

  @action
  loadMore() {
    this.events.loadMore();
  }

  @action
  async ping() {
    this.pingEnabled = false;

    try {
      await ajax(`/admin/api/web_hooks/${this.args.webhookId}/ping`, {
        type: "POST",
      });
    } catch (error) {
      this.pingEnabled = true;
      popupAjaxError(error);
    }
  }

  @action
  async redeliverFailed() {
    if (!this.failedEventIds.length) {
      this.dialog.alert(i18n("admin.web_hooks.events.no_events_to_redeliver"));
      this.redeliverEnabled = false;
      return;
    }

    return this.dialog.yesNoConfirm({
      message: i18n("admin.web_hooks.events.redeliver_failed_confirm", {
        count: this.failedEventIds.length,
      }),
      didConfirm: async () => {
        try {
          const response = await ajax(
            `/admin/api/web_hooks/${this.args.webhookId}/events/failed_redeliver`,
            { type: "POST", data: { event_ids: this.failedEventIds } }
          );
          response.event_ids?.forEach((id) => {
            const event = this.events.content?.find((e) => e.id === id);
            event?.set("redelivering", true);
          });

          const messages = [];
          const inProgressCount = response.in_progress_event_ids?.length;
          const uncertainCount = response.uncertain_event_ids?.length;
          if (inProgressCount) {
            messages.push(
              i18n("admin.web_hooks.events.redelivery_already_in_progress", {
                count: inProgressCount,
              })
            );
          }
          if (uncertainCount) {
            messages.push(
              i18n("admin.web_hooks.events.redelivery_outcome_unknown", {
                count: uncertainCount,
              })
            );
          }
          if (!response.event_ids?.length && !messages.length) {
            messages.push(
              i18n("admin.web_hooks.events.no_events_to_redeliver")
            );
          }
          if (messages.length) {
            this.dialog.alert(messages.join(" "));
          }
        } catch (error) {
          popupAjaxError(error);
        } finally {
          this.redeliverEnabled = false;
        }
      },
    });
  }

  @bind
  _addIncoming(data) {
    if (data.event_type === "ping") {
      this.pingEnabled = true;
    }

    if (data.type === "redelivered" || data.type === "redelivery_failed") {
      const delivery = data.web_hook_event;
      const event = this.events.content?.find((e) => e.id === delivery?.id);
      event?.setProperties({ ...delivery, redelivering: false });
      return;
    }

    if (!this.incomingEventIds.includes(data.web_hook_event_id)) {
      this.incomingEventIds.push(data.web_hook_event_id);
    }
  }

  <template>
    <div
      class="web-hook-events-listing"
      {{didInsert this.subscribe}}
      {{didUpdate this.reloadEvents @status}}
      {{willDestroy this.unsubscribe}}
    >
      <div class="web-hook-events-actions">
        <ComboBox
          class="delivery-status-filters"
          @content={{this.statuses}}
          @onChange={{fn (mut @status)}}
          @options={{hash none="admin.web_hooks.events.filter_status.all"}}
          @value={{@status}}
        />

        <DButton
          class="btn-default webhook-events__redeliver-button"
          @action={{this.redeliverFailed}}
          @disabled={{not this.redeliverEnabled}}
          @icon="arrows-rotate"
          @label="admin.web_hooks.events.redeliver_failed"
        />

        <DButton
          class="btn-default webhook-events__ping-button"
          @action={{this.ping}}
          @disabled={{not this.pingEnabled}}
          @icon="paper-plane"
          @label="admin.web_hooks.events.ping"
        />
      </div>

      {{#if this.events.content}}
        <DLoadMore @action={{this.loadMore}}>
          <div class="web-hook-events content-list">
            <div class="heading-container">
              <div class="col heading first status">
                {{i18n "admin.web_hooks.events.status"}}
              </div>
              <div class="col heading event-id">
                {{i18n "admin.web_hooks.events.event_id"}}
              </div>
              <div class="col heading timestamp">
                {{i18n "admin.web_hooks.events.timestamp"}}
              </div>
              <div class="col heading completion">
                {{i18n "admin.web_hooks.events.completion"}}
              </div>
              <div class="col heading actions">
                {{i18n "admin.web_hooks.events.actions"}}
              </div>
            </div>

            {{#if this.hasIncoming}}
              <a
                class="alert alert-info clickable"
                href
                tabindex="0"
                {{on "click" this.showInserted}}
              >
                <DCountI18n
                  @count={{this.incomingCount}}
                  @key="admin.web_hooks.events.incoming"
                />
              </a>
            {{/if}}

            <ul>
              {{#each this.events.content as |event|}}
                <WebhookEvent @event={{event}} />
              {{/each}}
            </ul>
          </div>

          <DConditionalLoadingSpinner @condition={{this.events.loadingMore}} />
        </DLoadMore>
      {{else}}
        <p>{{i18n "admin.web_hooks.events.none"}}</p>
      {{/if}}
    </div>
  </template>
}
