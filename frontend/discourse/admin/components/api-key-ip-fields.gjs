import ApiKeyIpSummary from "discourse/admin/components/api-key-ip-summary";
import IpAddressList from "discourse/admin/components/ip-address-list";
import {
  allowsAnyIp,
  includesCustomIps,
  includesSiteDefault,
} from "discourse/admin/lib/api-key-ips";
import { validateIpList } from "discourse/admin/lib/ip-address-list";
import { i18n } from "discourse-i18n";

function validateAddresses(name, value, { addError }) {
  const message = value.length
    ? validateIpList(value)
    : i18n("admin.api.ip.required");
  if (message) {
    addError(name, { title: i18n("admin.api.allowed_ips"), message });
  }
}

/**
 * Lists the ways a key can limit the addresses it is used from.
 *
 * @param {boolean} editing - Whether an existing key is edited; only then can it block every address.
 * @returns {Array<{id: string, name: string}>} The modes, in the order they are offered.
 */
function ipModeOptions(editing) {
  const options = [
    { id: "site", name: i18n("admin.api.ip.site") },
    { id: "only", name: i18n("admin.api.ip.only") },
    { id: "extend", name: i18n("admin.api.ip.extend") },
  ];
  if (editing) {
    options.push({ id: "block", name: i18n("admin.api.ip.block") });
  }
  return options;
}

const ApiKeyIpFields = <template>
  <div class="api-key-ip-fields" ...attributes>
    {{#if @invalid}}
      <@form.Alert @icon="triangle-exclamation" @type="warning">
        {{i18n "admin.api.ip.repair"}}
      </@form.Alert>
    {{/if}}
    <@form.Field
      @disabled={{@disabled}}
      @format="large"
      @name="ipMode"
      @showTitle={{not @editing}}
      @title={{i18n "admin.api.ip.title"}}
      @type="select"
      @validation="required"
      as |field|
    >
      <field.Control
        aria-label={{i18n "admin.api.ip.title"}}
        @options={{ipModeOptions @editing}}
        @variant="static"
      />
    </@form.Field>
    {{#if (includesSiteDefault @data.ipMode)}}
      <ApiKeyIpSummary
        @defaultInvalid={{@defaultInvalid}}
        @defaults={{@defaults}}
        @draft={{@data}}
      />
    {{/if}}
    {{#if (includesCustomIps @data.ipMode)}}
      <@form.Field
        @disabled={{@disabled}}
        @format="full"
        @name="ipAddresses"
        @title={{i18n "admin.api.allowed_ips"}}
        @type="custom"
        @validate={{validateAddresses}}
        as |field|
      >
        <field.Control>
          <IpAddressList
            @ariaDescribedby={{field.describedBy}}
            @disabled={{field.disabled}}
            @id={{field.id}}
            @onChange={{field.set}}
            @showInlineError={{not field.error}}
            @value={{field.value}}
          />
        </field.Control>
      </@form.Field>
      {{#if (allowsAnyIp @data.ipAddresses)}}
        <@form.Alert @icon="triangle-exclamation" @type="warning">
          {{i18n "admin.api.ip.unrestricted_entries"}}
        </@form.Alert>
      {{/if}}
    {{/if}}
  </div>
</template>;

export default ApiKeyIpFields;
