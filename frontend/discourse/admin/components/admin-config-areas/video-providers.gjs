import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import AdminConfigAreaEmptyList from "discourse/admin/components/admin-config-area-empty-list";
import SiteSetting from "discourse/admin/models/site-setting";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { number } from "discourse/lib/formatter";
import DButton from "discourse/ui-kit/d-button";
import DStatTiles from "discourse/ui-kit/d-stat-tiles";
import DToggleSwitch from "discourse/ui-kit/d-toggle-switch";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

// Adapters can come from plugins, which have no name translated here.
function adapterLabel(name) {
  return i18n(`admin.config.video.adapters.${name}`, { defaultValue: name });
}

function storageModeLabel(mode) {
  return i18n(`admin.config.video.storage_modes.${mode}`);
}

function retentionLabel(provider) {
  return i18n(
    `admin.config.video.retention.${provider.source_retention_policy}`,
    { count: provider.source_retention_days ?? 0 }
  );
}

export default class AdminConfigAreasVideoProviders extends Component {
  @service dialog;
  @service siteSettings;
  @service toasts;

  @tracked enabled = this.siteSettings.video_platform_enabled;
  @tracked providers = [...(this.args.model?.video_providers || [])];
  @tracked testingId = null;
  @tracked testResults = {};

  get stats() {
    return this.args.model?.stats || {};
  }

  @action
  async toggleEnabled() {
    const enabled = !this.enabled;
    this.enabled = enabled;
    try {
      await SiteSetting.update("video_platform_enabled", enabled);
      this.siteSettings.video_platform_enabled = enabled;
    } catch (error) {
      this.enabled = !enabled;
      popupAjaxError(error);
    }
  }

  @action
  testResultFor(provider) {
    return this.testResults[provider.id];
  }

  @action
  async testProvider(provider) {
    this.testingId = provider.id;
    try {
      const result = await ajax(
        `/admin/config/video/providers/${provider.id}/test`,
        {
          type: "POST",
        }
      );
      this.testResults = { ...this.testResults, [provider.id]: result };
    } catch (error) {
      const msg =
        error?.jqXHR?.responseJSON?.message ||
        error?.jqXHR?.responseJSON?.errors?.[0] ||
        i18n("admin.config.video.test_failed");
      this.testResults = {
        ...this.testResults,
        [provider.id]: { ok: false, message: msg },
      };
    } finally {
      this.testingId = null;
    }
  }

  @action
  async setDefault(provider) {
    try {
      const resp = await ajax(
        `/admin/config/video/providers/${provider.id}/set-default`,
        { type: "POST" }
      );
      this.providers = this.providers.map((p) =>
        p.id === provider.id ? resp.video_provider : { ...p, is_default: false }
      );
      this.toasts.success({
        duration: "short",
        data: { message: i18n("admin.config.video.default_updated") },
      });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  deleteProvider(provider) {
    this.dialog.deleteConfirm({
      message: i18n("admin.config.video.confirm_delete", {
        name: provider.name,
      }),
      didConfirm: async () => {
        try {
          await ajax(`/admin/config/video/providers/${provider.id}`, {
            type: "DELETE",
          });
          this.providers = this.providers.filter((p) => p.id !== provider.id);
          this.toasts.success({
            duration: "short",
            data: { message: i18n("admin.config.video.deleted") },
          });
        } catch (error) {
          popupAjaxError(error);
        }
      },
    });
  }

  <template>
    <div class="admin-video-providers">
      <div class="admin-video-providers__status">
        <DToggleSwitch
          class="admin-video-providers__enabled"
          @label="admin.config.video.enabled"
          @state={{this.enabled}}
          {{on "click" this.toggleEnabled}}
        />
        {{#unless this.enabled}}
          <p class="admin-video-providers__status-hint">
            {{i18n "admin.config.video.disabled_hint"}}
          </p>
        {{/unless}}
      </div>

      <DStatTiles class="admin-video-providers__stats" as |stats|>
        <stats.Tile
          @label={{i18n "admin.config.video.stats.total"}}
          @value={{this.stats.total_assets}}
        />
        <stats.Tile
          @label={{i18n "admin.config.video.stats.ready"}}
          @value={{this.stats.ready_assets}}
        />
        <stats.Tile
          @label={{i18n "admin.config.video.stats.processing"}}
          @value={{this.stats.processing_assets}}
        />
        <stats.Tile
          @label={{i18n "admin.config.video.stats.failed"}}
          @value={{this.stats.failed_assets}}
        />
      </DStatTiles>

      {{#if this.providers.length}}
        <table class="d-table admin-video-providers__table">
          <thead class="d-table__header">
            <tr class="d-table__row">
              <th class="d-table__header-cell">
                {{i18n "admin.config.video.columns.provider"}}
              </th>
              <th class="d-table__header-cell">
                {{i18n "admin.config.video.columns.adapter"}}
              </th>
              <th class="d-table__header-cell">
                {{i18n "admin.config.video.columns.retention"}}
              </th>
              <th class="d-table__header-cell">
                {{i18n "admin.config.video.columns.assets"}}
              </th>
              <th class="d-table__header-cell"></th>
            </tr>
          </thead>
          <tbody class="d-table__body">
            {{#each this.providers key="id" as |provider|}}
              <tr
                class="d-table__row admin-video-providers__row"
                data-provider-id={{provider.id}}
              >
                <td class="d-table__cell --overview">
                  <LinkTo
                    class="d-table__overview-link"
                    @model={{provider.id}}
                    @route="adminConfig.video.edit"
                  >
                    <span class="d-table__overview-name">
                      {{provider.name}}
                    </span>
                  </LinkTo>
                  <div class="admin-video-providers__badges">
                    {{#if provider.is_default}}
                      <span class="admin-video-providers__badge --default">
                        {{i18n "admin.config.video.badges.default"}}
                      </span>
                    {{/if}}
                    {{#if provider.seeded}}
                      <span class="admin-video-providers__badge --seeded">
                        {{i18n "admin.config.video.badges.seeded"}}
                      </span>
                    {{/if}}
                    <span class="admin-video-providers__badge">
                      {{storageModeLabel provider.storage_mode}}
                    </span>
                  </div>
                  {{#let (this.testResultFor provider) as |result|}}
                    {{#if result}}
                      <div
                        class={{dConcatClass
                          "admin-video-providers__test-result"
                          (if result.ok "is-ok" "is-error")
                        }}
                        role="status"
                      >
                        {{dIcon (if result.ok "check" "triangle-exclamation")}}
                        <span>{{result.message}}</span>
                      </div>
                    {{/if}}
                  {{/let}}
                </td>
                <td class="d-table__cell --detail">
                  <div class="d-table__mobile-label">
                    {{i18n "admin.config.video.columns.adapter"}}
                  </div>
                  {{adapterLabel provider.adapter}}
                </td>
                <td class="d-table__cell --detail">
                  <div class="d-table__mobile-label">
                    {{i18n "admin.config.video.columns.retention"}}
                  </div>
                  {{retentionLabel provider}}
                </td>
                <td class="d-table__cell --detail">
                  <div class="d-table__mobile-label">
                    {{i18n "admin.config.video.columns.assets"}}
                  </div>
                  {{number provider.assets_count}}
                </td>
                <td class="d-table__cell --controls">
                  <div class="d-table__cell-actions">
                    <DButton
                      class="btn-default btn-small admin-video-providers__test-btn"
                      @action={{fn this.testProvider provider}}
                      @disabled={{this.testingId}}
                      @icon="plug"
                      @isLoading={{eq this.testingId provider.id}}
                      @label="admin.config.video.actions.test"
                    />
                    {{#unless provider.is_default}}
                      <DButton
                        class="btn-default btn-small admin-video-providers__default-btn"
                        @action={{fn this.setDefault provider}}
                        @label="admin.config.video.actions.set_default"
                      />
                    {{/unless}}
                    <DButton
                      class="btn-default btn-small admin-video-providers__edit-btn"
                      @icon="pencil"
                      @label="admin.config.video.actions.edit"
                      @route="adminConfig.video.edit"
                      @routeModels={{array provider.id}}
                    />
                    {{#unless provider.seeded}}
                      <DButton
                        class="btn-danger btn-small admin-video-providers__delete-btn"
                        @action={{fn this.deleteProvider provider}}
                        @icon="trash-can"
                        @title="admin.config.video.actions.delete"
                      />
                    {{/unless}}
                  </div>
                </td>
              </tr>
            {{/each}}
          </tbody>
        </table>
      {{else}}
        <AdminConfigAreaEmptyList
          @ctaLabel="admin.config.video.add_provider"
          @ctaRoute="adminConfig.video.new"
          @emptyLabel="admin.config.video.empty"
        />
      {{/if}}
    </div>
  </template>
}
