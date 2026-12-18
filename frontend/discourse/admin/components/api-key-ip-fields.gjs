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
      <field.Control aria-label={{i18n "admin.api.ip.title"}} as |select|>
        <select.Option @value="site">{{i18n
            "admin.api.ip.site"
          }}</select.Option>
        <select.Option @value="only">{{i18n
            "admin.api.ip.only"
          }}</select.Option>
        <select.Option @value="extend">{{i18n
            "admin.api.ip.extend"
          }}</select.Option>
        {{#if @editing}}
          <select.Option @value="block">{{i18n
              "admin.api.ip.block"
            }}</select.Option>
        {{/if}}
      </field.Control>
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
