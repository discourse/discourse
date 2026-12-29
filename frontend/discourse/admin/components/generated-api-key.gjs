import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import ApiKeyIpSummary from "discourse/admin/components/api-key-ip-summary";
import { formatApiKeyExpiry } from "discourse/admin/lib/api-keys";
import { clipboardCopy } from "discourse/lib/utilities";
import DButton from "discourse/ui-kit/d-button";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

/**
 * Shows a newly created API key once, with a summary of what it can do.
 * Yields so the caller can provide the way out of this screen.
 */
export default class GeneratedApiKey extends Component {
  @service toasts;

  get scopeModeLabel() {
    return i18n(`admin.api.scopes.${this.args.apiKey.scope_mode}`);
  }

  @action
  async copyApiKey() {
    try {
      await clipboardCopy(this.args.apiKey.key);
      this.toasts.success({
        data: { message: i18n("admin.api_keys.key_copied_to_clipboard") },
        duration: "short",
      });
    } catch {
      this.toasts.error({
        data: { message: i18n("admin.api_keys.key_copy_failed") },
        duration: "short",
      });
    }
  }

  <template>
    <div class="generated-api-key-container">
      <div class="alert alert-warning">
        {{dIcon "triangle-exclamation"}}
        <span>{{i18n "admin.api.not_shown_again"}}</span>
      </div>

      {{#if @apiKey.scope_mode}}
        <div class="generated-api-key__details">
          {{#if @apiKey.description}}
            <div class="generated-api-key__detail-row">
              <span class="generated-api-key__label">{{i18n
                  "admin.api.description"
                }}</span>
              <span>{{@apiKey.description}}</span>
            </div>
          {{/if}}
          <div class="generated-api-key__detail-row">
            <span class="generated-api-key__label">{{i18n
                "admin.api.scope_mode"
              }}</span>
            <span>{{this.scopeModeLabel}}</span>
          </div>
          <div class="generated-api-key__detail-row">
            <span class="generated-api-key__label">{{i18n
                "admin.api.expires"
              }}</span>
            <span>{{formatApiKeyExpiry @apiKey.expires_at}}</span>
          </div>
          {{#unless (eq @apiKey.allowed_ips undefined)}}
            <div class="generated-api-key__detail-row">
              <span class="generated-api-key__label">{{i18n
                  "admin.api.ip.title"
                }}</span>
              <ApiKeyIpSummary
                @defaultInvalid={{@apiKey.default_allowed_ips_invalid}}
                @defaults={{@apiKey.default_allowed_ips}}
                @entries={{@apiKey.allowed_ips}}
                @generated={{true}}
                @invalid={{@apiKey.allowed_ips_invalid}}
              />
            </div>
          {{/unless}}
          {{#if (eq @apiKey.scope_mode "granular")}}
            <div class="generated-api-key__detail-row">
              <span class="generated-api-key__label">{{i18n
                  "admin.api.scopes.title"
                }}</span>
              <span class="generated-api-key__scope-badges">
                {{#each @apiKey.api_key_scopes as |scope|}}
                  <span class="generated-api-key__scope-badge">
                    {{scope.resource}}:{{scope.key}}
                    {{#each-in scope.allowed_parameters as |paramName values|}}
                      <span
                        class="generated-api-key__scope-param"
                      >({{paramName}}: {{values}})</span>
                    {{/each-in}}
                  </span>
                {{/each}}
              </span>
            </div>
          {{/if}}
        </div>
      {{/if}}

      <div class="generated-api-key__key-row">
        <code class="generated-api-key">{{@apiKey.key}}</code>
        <DButton
          class="btn-default generated-api-key__copy-btn"
          @action={{this.copyApiKey}}
          @icon="copy"
          @immediate={{true}}
          @label="admin.api_keys.copy_key"
        />
      </div>

      {{yield}}
    </div>
  </template>
}
