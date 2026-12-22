import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import { findAdminIaFeature } from "discourse/admin/lib/admin-ia-registry";
import { ajax } from "discourse/lib/ajax";
import getURL from "discourse/lib/get-url";
import { clipboardCopy } from "discourse/lib/utilities";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DPill from "discourse/ui-kit/d-pill";
import DStatTiles from "discourse/ui-kit/d-stat-tiles";
import dFormatDate from "discourse/ui-kit/helpers/d-format-date";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const TAB_URL = /^\/admin\/features\/([^/?#]+)\/([^/?#]+)/;

const PILL_TYPES = {
  on: "success",
  off: "neutral",
  needs_setup: "warning",
  error: "danger",
};

/**
 * Spike: a feature's Overview tab, built from the
 * shared parts of the summary its server loader returns
 * (AdminFeatureSummaries): status, facts, key numbers, a setup checklist
 * while something is left to do, recent activity and links. A link to a tab
 * the feature doesn't have (a plugin that is off has no pages) is plain text.
 */
export default class AdminFeatureOverview extends Component {
  @service toasts;

  @tracked summary = null;
  @tracked loading = true;
  @tracked failed = false;

  linkTo = (url) => {
    const [, feature, tabId] = url?.match(TAB_URL) ?? [];
    const tabs =
      feature === this.args.feature && findAdminIaFeature(feature)?.item.tabs;
    const missing = tabs && tabs.every((tab) => tab.id !== tabId);
    return url && !missing ? getURL(url) : null;
  };

  constructor() {
    super(...arguments);
    this.load();
  }

  get pillType() {
    return PILL_TYPES[this.summary.status?.state] ?? "neutral";
  }

  get setupLeft() {
    return (this.summary.checklist ?? []).some((step) => !step.complete);
  }

  @action
  async load() {
    this.loading = true;
    this.failed = false;
    try {
      this.summary = await ajax(
        `/admin/feature-summaries/${this.args.feature}.json`
      );
    } catch {
      this.failed = true;
    } finally {
      this.loading = false;
    }
  }

  @action
  copy(value) {
    if (clipboardCopy(value)) {
      this.toasts.success({
        duration: "short",
        data: { message: i18n("admin.new_navigation.overview.copied") },
      });
    }
  }

  <template>
    <div class="admin-feature-overview">
      <DConditionalLoadingSpinner @condition={{this.loading}}>
        {{#if this.failed}}
          <div class="admin-feature-overview__error">
            {{i18n "admin.new_navigation.overview.load_error"}}
            <DButton
              class="btn-default btn-small admin-feature-overview__retry"
              @action={{this.load}}
              @label="admin.new_navigation.overview.retry"
            />
          </div>
        {{else if this.summary}}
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
                      <DButton
                        class="btn-transparent btn-small admin-feature-overview__copy"
                        @action={{fn this.copy fact.value}}
                        @icon="copy"
                        @title="admin.new_navigation.overview.copy"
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
        {{/if}}
      </DConditionalLoadingSpinner>
    </div>
  </template>
}
