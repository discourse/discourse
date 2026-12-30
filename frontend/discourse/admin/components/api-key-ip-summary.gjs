import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { LinkTo } from "@ember/routing";
import {
  allowsAnyIp,
  includesSiteDefault,
  ipAccess,
  ipFormData,
} from "discourse/admin/lib/api-key-ips";
import DTooltip from "discourse/float-kit/components/d-tooltip";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

function formatRanges(ips) {
  return ips.join(", ");
}

const IpRanges = <template>
  {{#if (allowsAnyIp @ips)}}
    {{i18n "admin.api.ip.any"}}
    <DTooltip @content={{formatRanges @ips}} @icon="circle-info" />
  {{else if (gt @ips.length 3)}}
    <details>
      <summary>{{i18n "admin.api.ip.entries" count=@ips.length}}</summary>
      {{formatRanges @ips}}
    </details>
  {{else}}
    {{formatRanges @ips}}
  {{/if}}
</template>;

export default class ApiKeyIpSummary extends Component {
  @cached
  get policy() {
    return this.args.draft ?? ipFormData(this.args.entries);
  }

  get combinedAny() {
    const { ipMode, ipAddresses } = this.policy;
    return (
      ipMode === "extend" &&
      !allowsAnyIp(this.args.defaults) &&
      !allowsAnyIp(ipAddresses) &&
      ipAccess(this.policy, this.args.defaults) === "any"
    );
  }

  get emptyDefaultWarning() {
    const reason = this.args.defaultInvalid ? "invalid" : "empty";
    const effect = this.policy.ipMode === "extend" ? "own_only" : "blocked";
    return i18n(`admin.api.ip.default_${reason}_${effect}`);
  }

  get unrestrictedDefault() {
    return this.policy.ipMode === "extend" && allowsAnyIp(this.args.defaults);
  }

  <template>
    <div class="api-key-ip-summary" ...attributes>
      {{#if @invalid}}
        <span class="api-key-ip-summary__warning">
          {{dIcon "triangle-exclamation"}}
          {{i18n "admin.api.ip.invalid"}}
        </span>
      {{else if (eq this.policy.ipMode "block")}}
        <span class="api-key-ip-summary__warning">
          {{dIcon "ban"}}
          {{i18n "admin.api.ip.blocked"}}
        </span>
      {{else}}
        {{#if (and (not @draft) this.policy.ipAddresses.length)}}
          <div class="api-key-ip-summary__own">
            <IpRanges @ips={{this.policy.ipAddresses}} />
          </div>
        {{/if}}
        {{#if (includesSiteDefault this.policy.ipMode)}}
          <div class="api-key-ip-summary__default">
            {{#if this.unrestrictedDefault}}
              <span class="api-key-ip-summary__warning">
                {{dIcon "triangle-exclamation"}}
                {{i18n "admin.api.ip.unrestricted_default"}}
              </span>
            {{else if @defaults.length}}
              {{#if (not (and @draft (eq this.policy.ipMode "site")))}}
                {{i18n "admin.api.ip.default_label"}}
              {{/if}}
              <IpRanges @ips={{@defaults}} />
            {{else}}
              <span class="api-key-ip-summary__warning">
                {{dIcon "triangle-exclamation"}}
                {{this.emptyDefaultWarning}}
              </span>
            {{/if}}
            {{#unless @generated}}
              <LinkTo
                class="api-key-ip-summary__link"
                @query={{hash filter="api_key_default_allowed_ips"}}
                @route="adminApiKeys.settings"
              >{{i18n "admin.api.ip.edit_default"}}</LinkTo>
            {{/unless}}
          </div>
          {{#if this.combinedAny}}
            <span class="api-key-ip-summary__warning">{{dIcon
                "triangle-exclamation"
              }}
              {{i18n "admin.api.ip.combined_any"}}</span>
          {{/if}}
        {{/if}}
      {{/if}}
    </div>
  </template>
}
