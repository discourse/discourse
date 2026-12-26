import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import { findAdminIaFeature } from "discourse/admin/lib/admin-ia-registry";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import getURL from "discourse/lib/get-url";
import DCopyButton from "discourse/ui-kit/d-copy-button";
import DPill from "discourse/ui-kit/d-pill";
import DStatTiles from "discourse/ui-kit/d-stat-tiles";
import dFormatDate from "discourse/ui-kit/helpers/d-format-date";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const TAB_URL = /^\/admin\/features\/[^/]+\/([^/?#]+)\/([^/?#]+)/;

const PILL_TYPES = {
  on: "success",
  off: "neutral",
  needs_setup: "warning",
  error: "danger",
};

/**
 * A feature's Overview tab, built from the summary its server loader returns
 * (`AdminFeatureSummaries`): status, facts, key numbers, a setup checklist
 * while a step is left, recent activity and links. The summary's URLs are
 * root-relative, so they get the subfolder prefix here. Those to the feature's
 * missing tabs (a plugin that is off has no pages) aren't linked.
 */
export default class AdminFeatureOverview extends Component {
  @service appEvents;

  @tracked summary = null;

  linkTo = (url) => {
    const [, feature, tabId] = url?.match(TAB_URL) ?? [];
    const tabs =
      feature === this.args.feature && findAdminIaFeature(feature)?.tabs;
    const missing = tabs && tabs.every((tab) => tab.id !== tabId);
    return url && !missing ? getURL(url) : null;
  };

  constructor() {
    super(...arguments);
    this.appEvents.on("site-settings:saved", this, this.refresh);
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.appEvents.off("site-settings:saved", this, this.refresh);
  }

  get pillType() {
    return PILL_TYPES[this.summary.status?.state] ?? "neutral";
  }

  get setupLeft() {
    return (this.summary.checklist ?? []).some((step) => !step.complete);
  }

  @action
  async load() {
    this.summary = await ajax(
      `/admin/feature-summaries/${encodeURIComponent(this.args.feature)}.json`
    );
  }

  // The switch in the page's header changes what the summary says.
  async refresh() {
    try {
      await this.load();
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <div class="admin-feature-overview">
      <AdminLoadedContent @load={{this.load}} @loaded={{this.summary}}>
        {{#if this.summary.status}}
          <div class="admin-feature-overview__status">
            <DPill
              data-state={{this.summary.status.state}}
              @label={{this.summary.status.label}}
              @type={{this.pillType}}
            />
          </div>
        {{/if}}

        {{#if this.summary.facts.length}}
          <dl class="admin-feature-overview__facts">
            {{#each this.summary.facts as |fact|}}
              <div class="admin-feature-overview__fact">
                <dt>{{fact.label}}</dt>
                <dd>
                  {{#if fact.copy}}
                    <code>{{fact.value}}</code>
                    <DCopyButton
                      @ariaLabel={{i18n "admin.new_navigation.overview.copy"}}
                      @copyClass="btn-transparent btn-small admin-feature-overview__copy"
                      @value={{fact.value}}
                    />
                  {{else}}
                    {{fact.value}}
                  {{/if}}
                </dd>
              </div>
            {{/each}}
          </dl>
        {{/if}}

        <div class="admin-feature-overview__cards">
          {{#if this.setupLeft}}
            <AdminConfigAreaCard
              class="admin-feature-overview__setup"
              @heading="admin.new_navigation.overview.setup"
            >
              <:content>
                <ol class="admin-feature-overview__checklist">
                  {{#each this.summary.checklist as |step|}}
                    <li
                      class="admin-feature-overview__step
                        {{if step.complete '--complete'}}"
                    >
                      {{dIcon (if step.complete "circle-check" "far-circle")}}
                      {{#let (this.linkTo step.url) as |href|}}
                        {{#if href}}
                          <a href={{href}}>{{step.label}}</a>
                        {{else}}
                          <span>{{step.label}}</span>
                        {{/if}}
                      {{/let}}
                    </li>
                  {{/each}}
                </ol>
              </:content>
            </AdminConfigAreaCard>
          {{/if}}

          {{#each this.summary.numbers as |group|}}
            <AdminConfigAreaCard
              class="admin-feature-overview__numbers"
              @translatedHeading={{group.heading}}
            >
              <:content>
                <DStatTiles as |tiles|>
                  {{#each group.items as |number|}}
                    <tiles.Tile
                      @formattedValue={{number.formatted}}
                      @label={{number.label}}
                      @tooltip={{number.tooltip}}
                      @url={{this.linkTo number.url}}
                      @value={{number.value}}
                    />
                  {{/each}}
                </DStatTiles>
              </:content>
            </AdminConfigAreaCard>
          {{/each}}

          {{#if this.summary.activity.items.length}}
            <AdminConfigAreaCard
              class="admin-feature-overview__activity"
              @heading="admin.new_navigation.overview.activity"
            >
              <:headerAction>
                {{#if this.summary.activity.url}}
                  <a
                    class="admin-feature-overview__view-all"
                    href={{getURL this.summary.activity.url}}
                  >{{i18n "admin.new_navigation.home.view_all"}}</a>
                {{/if}}
              </:headerAction>
              <:content>
                <ul class="admin-feature-overview__list">
                  {{#each this.summary.activity.items as |entry|}}
                    <li class="admin-feature-overview__list-item">
                      {{#if entry.url}}
                        <a href={{getURL entry.url}}>{{entry.label}}</a>
                      {{else}}
                        {{entry.label}}
                      {{/if}}
                      <span class="admin-feature-overview__list-meta">
                        {{dFormatDate entry.at leaveAgo="true"}}
                      </span>
                    </li>
                  {{/each}}
                </ul>
              </:content>
            </AdminConfigAreaCard>
          {{/if}}
        </div>

        {{#if this.summary.links.length}}
          <ul class="admin-feature-overview__links">
            {{#each this.summary.links as |link|}}
              <li><a href={{getURL link.url}}>{{link.label}}</a></li>
            {{/each}}
          </ul>
        {{/if}}
      </AdminLoadedContent>
    </div>
  </template>
}
