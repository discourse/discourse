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
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import DLoadMore from "discourse/ui-kit/d-load-more";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

export default class WebhookEvents extends Component {
  @service messageBus;
  @service siteSettings;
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

  get statusOptions() {
    return ["all", "successful", "failed"].map((value) => ({
      value,
      label: i18n(`admin.web_hooks.events.filter_status.${value}`),
    }));
  }

  @action
  async loadEvents() {
    const { status, webhookId } = this.args;

    try {
      const events = await this.store.findAll("web-hook-event", {
        webhookId,
        status,
      });
      // A slower answer to an earlier status would replace the latest one's.
      if (status !== this.args.status) {
        return;
      }
      this.events = events;
    } catch (error) {
      popupAjaxError(error);
    }

    this.redeliverEnabled = this.failedEventIds.length;
  }

  @action
  changeStatus(update, value) {
    update(value === "all" ? undefined : value);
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
          if (response.event_ids?.length) {
            response.event_ids.map((id) => {
              const event = this.events.content.find((e) => e.id === id);
              event.set("redelivering", true);
            });
          } else {
            this.dialog.alert(
              i18n("admin.web_hooks.events.no_events_to_redeliver")
            );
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

    if (data.type === "redelivered") {
      const event = this.events.content.find(
        (e) => e.id === data.web_hook_event.id
      );

      event.setProperties({
        response_body: data.web_hook_event.response_body,
        response_headers: data.web_hook_event.response_headers,
        status: data.web_hook_event.status,
        redelivering: false,
      });
      return;
    }

    if (data.type === "redelivery_failed") {
      const event = this.events.content.find(
        (e) => e.id === data.web_hook_event_id
      );
      event.set("redelivering", false);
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
      {{didUpdate this.loadEvents @status}}
      {{willDestroy this.unsubscribe}}
    >
      {{#if this.siteSettings.admin_new_navigation}}
        <DPageSubheader>
          <:actions as |actions|>
            <actions.Default
              class="webhook-events__redeliver-button"
              @action={{this.redeliverFailed}}
              @disabled={{not this.redeliverEnabled}}
              @icon="arrows-rotate"
              @label="admin.web_hooks.events.redeliver_failed"
            />
            <actions.Default
              class="webhook-events__ping-button"
              @action={{this.ping}}
              @disabled={{not this.pingEnabled}}
              @icon="paper-plane"
              @label="admin.web_hooks.events.ping"
            />
          </:actions>
        </DPageSubheader>

        <DFilterControls
          @dropdownOptions={{this.statusOptions}}
          @dropdownValue={{@status}}
          @onDropdownChange={{fn this.changeStatus (fn (mut @status))}}
          @showNoResults={{false}}
          @showTextFilter={{false}}
        />
      {{else}}
        <div class="web-hook-events-actions">
          {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
          {{#if this.siteSettings.enable_new_select_controls}}
            <DSelect
              class="delivery-status-filters"
              @noneOption={{true}}
              @onChange={{fn (mut @status)}}
              @options={{this.statuses}}
              @texts={{hash
                ariaLabel=(i18n "admin.web_hooks.events.filter_by_status")
                noneLabel=(i18n "admin.web_hooks.events.filter_status.all")
              }}
              @value={{@status}}
              @variant="static"
            />
          {{else}}
            <ComboBox
              class="delivery-status-filters"
              @content={{this.statuses}}
              @onChange={{fn (mut @status)}}
              @options={{hash none="admin.web_hooks.events.filter_status.all"}}
              @value={{@status}}
            />
          {{/if}}

          <DButton
            class="btn-default"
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
      {{/if}}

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
