import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import ScreenedIpAddress from "discourse/admin/models/screened-ip-address";
import Form from "discourse/components/form";
import { extractError } from "discourse/lib/ajax-error";
import DModal from "discourse/ui-kit/d-modal";
import { i18n } from "discourse-i18n";

// Adds an IP address to block or allow. `@model.onAdd` gets the saved record.
export default class ScreenedIpAddressModal extends Component {
  @service siteSettings;

  data = { ip_address: "", action_name: "block" };
  formApi = null;

  get actionOptions() {
    return [
      "block",
      "do_nothing",
      ...(this.siteSettings.use_admin_ip_allowlist ? ["allow_admin"] : []),
    ].map((id) => ({
      id,
      name: i18n(`admin.logs.screened_ips.actions.${id}`),
    }));
  }

  @action
  registerApi(api) {
    this.formApi = api;
  }

  @action
  async save(data) {
    try {
      const result = await ScreenedIpAddress.create({
        ip_address: data.ip_address.trim(),
        action_name: data.action_name,
      }).save();
      this.args.model.onAdd(
        ScreenedIpAddress.create(result.screened_ip_address)
      );
      this.args.closeModal();
    } catch (error) {
      this.formApi.addError("ip_address", {
        title: i18n("admin.logs.screened_ips.form.ip_address"),
        message: extractError(error),
      });
    }
  }

  <template>
    <DModal
      class="screened-ip-address-modal"
      @closeModal={{@closeModal}}
      @inline={{@inline}}
      @title={{i18n "admin.logs.screened_ips.form.add_title"}}
    >
      <:body>
        <Form
          @data={{this.data}}
          @onRegisterApi={{this.registerApi}}
          @onSubmit={{this.save}}
          as |form|
        >
          <form.Field
            @format="full"
            @name="ip_address"
            @title={{i18n "admin.logs.screened_ips.form.ip_address"}}
            @type="input"
            @validation="required"
            as |field|
          >
            <field.Control autocapitalize="off" autocorrect="off" />
          </form.Field>
          <form.Field
            @format="full"
            @name="action_name"
            @title={{i18n "admin.logs.action"}}
            @type="select"
            @validation="required"
            as |field|
          >
            <field.Control
              @includeNone={{false}}
              @options={{this.actionOptions}}
              @variant="static"
            />
          </form.Field>
          <form.Submit @label="admin.logs.screened_ips.form.add" />
        </Form>
      </:body>
    </DModal>
  </template>
}
