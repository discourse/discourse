import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DStatTiles from "discourse/ui-kit/d-stat-tiles";
import DToggleSwitch from "discourse/ui-kit/d-toggle-switch";
import { i18n } from "discourse-i18n";

// Today's Discourse ID card. `@model` is the discourse-id config JSON.
export default class DiscourseIdAdmin extends Component {
  @service dialog;
  @service toasts;

  @tracked isRegenerating = false;
  @tracked enabled;

  constructor() {
    super(...arguments);
    this.enabled = this.args.model.enabled;
  }

  get regenerateDisabled() {
    return !this.args.model.configured || this.isRegenerating;
  }

  @action
  async regenerateCredentials() {
    this.dialog.confirm({
      message: i18n("admin.config.discourse_id.regenerate_confirm"),
      didConfirm: async () => {
        this.isRegenerating = true;
        try {
          await ajax(
            "/admin/config/login-and-authentication/discourse-id/regenerate",
            {
              type: "POST",
            }
          );
          this.toasts.success({
            data: {
              message: i18n("admin.config.discourse_id.regenerate_success"),
            },
            duration: "short",
          });
        } catch (error) {
          popupAjaxError(error);
        } finally {
          this.isRegenerating = false;
        }
      },
    });
  }

  @action
  async toggleEnabled() {
    this.enabled = !this.enabled;
    try {
      await ajax(
        "/admin/config/login-and-authentication/discourse-id/settings",
        {
          type: "PUT",
          data: { enabled: this.enabled },
        }
      );
    } catch (error) {
      this.enabled = !this.enabled;
      popupAjaxError(error);
    }
  }

  <template>
    <div class="admin-config-area discourse-id-admin">
      <div class="admin-config-area__primary-content">
        <AdminConfigAreaCard @heading="admin.config.discourse_id.title">
          <:headerAction>
            <PluginOutlet
              @name="discourse-id-toggle"
              @outletArgs={{lazyHash
                enabled=this.enabled
                toggleEnabled=this.toggleEnabled
              }}
            >
              <DToggleSwitch
                @state={{this.enabled}}
                {{on "click" this.toggleEnabled}}
              />
            </PluginOutlet>
          </:headerAction>
          <:content>
            <p class="admin-config-area-card__description">
              {{i18n "admin.config.discourse_id.description"}}
              <a
                href="https://id.discourse.com"
                rel="noopener noreferrer"
                target="_blank"
              >{{i18n "admin.config.discourse_id.learn_more"}}</a>
            </p>

            <DStatTiles as |tiles|>
              <tiles.Tile
                @label={{i18n "admin.config.discourse_id.stats.total_users"}}
                @value={{@model.stats.total_users}}
              />
              <tiles.Tile
                @label={{i18n
                  "admin.config.discourse_id.stats.signups_30_days"
                }}
                @value={{@model.stats.signups_30_days}}
              />
              <tiles.Tile
                @label={{i18n "admin.config.discourse_id.stats.logins_30_days"}}
                @value={{@model.stats.logins_30_days}}
              />
            </DStatTiles>

            <DButton
              class="btn-default btn-small discourse-id-admin__regenerate"
              @action={{this.regenerateCredentials}}
              @disabled={{this.regenerateDisabled}}
              @isLoading={{this.isRegenerating}}
              @label="admin.config.discourse_id.regenerate_credentials"
            />
          </:content>
        </AdminConfigAreaCard>
      </div>
    </div>
  </template>
}
