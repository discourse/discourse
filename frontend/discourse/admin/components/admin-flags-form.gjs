import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import {
  adminPageRoute,
  transitionToAdminPage,
} from "discourse/admin/lib/admin-detail-routes";
import BackButton from "discourse/components/back-button";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { bind } from "discourse/lib/decorators";
import PostActionType from "discourse/models/post-action-type";
import MultiSelect from "discourse/select-kit/components/multi-select";
import { i18n } from "discourse-i18n";

export default class AdminFlagsForm extends Component {
  @service router;
  @service site;
  @service siteSettings;

  get listRoute() {
    return adminPageRoute("adminConfig.flags", [], this.siteSettings);
  }

  get isUpdate() {
    return this.args.flag;
  }

  @cached
  get formData() {
    if (this.isUpdate) {
      return {
        name: this.args.flag.name,
        description: this.args.flag.description,
        appliesTo: this.args.flag.applies_to,
        requireMessage: this.args.flag.require_message,
        enabled: this.args.flag.enabled,
        autoActionType: this.args.flag.auto_action_type,
      };
    } else {
      return {
        enabled: true,
        requireMessage: false,
        autoActionType: false,
      };
    }
  }

  get header() {
    return this.isUpdate
      ? "admin.config_areas.flags.form.edit_header"
      : "admin.config_areas.flags.form.add_header";
  }

  get appliesToValues() {
    return this.site.valid_flag_applies_to_types.map((type) => {
      return {
        name: i18n(
          `admin.config_areas.flags.form.${type
            .toLowerCase()
            .replace("::", "_")}`
        ),
        id: type,
      };
    });
  }

  validateAppliesTo(name, value, { addError }) {
    if (value && value.length === 0) {
      addError("appliesTo", {
        title: i18n("admin.config_areas.flags.form.applies_to"),
        message: i18n("admin.config_areas.flags.form.invalid_applies_to"),
      });
    }
  }

  @action
  save({
    name,
    description,
    appliesTo,
    requireMessage,
    enabled,
    autoActionType,
  }) {
    const createOrUpdate = this.isUpdate ? this.update : this.create;
    const data = {
      name,
      description,
      enabled,
      applies_to: appliesTo,
      require_message: requireMessage,
      auto_action_type: autoActionType,
    };
    createOrUpdate(data);
  }

  @bind
  async create(data) {
    try {
      const response = await ajax("/admin/config/flags", {
        type: "POST",
        data,
      });
      this.site.flagTypes.push(PostActionType.create(response.flag));
      this.#toList();
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @bind
  async update(data) {
    try {
      const response = await ajax(`/admin/config/flags/${this.args.flag.id}`, {
        type: "PUT",
        data,
      });

      this.args.flag.name = response.flag.name;
      this.args.flag.description = response.flag.description;
      this.args.flag.applies_to = response.flag.applies_to;
      this.args.flag.require_message = response.flag.require_message;
      this.args.flag.enabled = response.flag.enabled;
      this.args.flag.auto_action_type = response.flag.auto_action_type;
      this.#toList();
    } catch (error) {
      popupAjaxError(error);
    }
  }

  #toList() {
    transitionToAdminPage(this.router, this.siteSettings, "adminConfig.flags");
  }

  <template>
    <BackButton
      @label="admin.config_areas.flags.back"
      @models={{this.listRoute.models}}
      @route={{this.listRoute.route}}
    />
    <div class="admin-config-area">
      <div class="admin-config-area__primary-content admin-flag-form">
        <AdminConfigAreaCard @heading={{this.header}}>
          <:content>
            <Form @data={{this.formData}} @onSubmit={{this.save}} as |form|>
              <form.Alert @icon="circle-info" @type="warning">
                {{#if this.isUpdate}}
                  {{i18n "admin.config_areas.flags.form.edit_warning"}}
                {{else}}
                  {{i18n "admin.config_areas.flags.form.create_warning"}}
                {{/if}}
              </form.Alert>

              <form.Field
                @format="large"
                @name="name"
                @title={{i18n "admin.config_areas.flags.form.name"}}
                @type="input"
                @validation="required|length:3,200"
                as |field|
              >
                <field.Control />
              </form.Field>

              <form.Field
                @format="large"
                @name="description"
                @title={{i18n "admin.config_areas.flags.form.description"}}
                @type="textarea"
                @validation="required|length:3,1000"
                as |field|
              >
                <field.Control @height={{60}} />
              </form.Field>

              <form.Field
                @format="large"
                @name="appliesTo"
                @title={{i18n "admin.config_areas.flags.form.applies_to"}}
                @type="custom"
                @validate={{this.validateAppliesTo}}
                @validation="required"
                as |field|
              >
                <field.Control>
                  <MultiSelect
                    class="admin-flag-form__applies-to"
                    @content={{this.appliesToValues}}
                    @id={{field.id}}
                    @onChange={{field.set}}
                    @options={{hash allowAny=false}}
                    @value={{field.value}}
                  />
                </field.Control>
              </form.Field>

              <form.CheckboxGroup as |checkboxGroup|>
                <checkboxGroup.Field
                  @format="full"
                  @name="requireMessage"
                  @title={{i18n
                    "admin.config_areas.flags.form.require_message"
                  }}
                  @type="checkbox"
                  as |field|
                >
                  <field.Control>
                    {{i18n
                      "admin.config_areas.flags.form.require_message_description"
                    }}
                  </field.Control>
                </checkboxGroup.Field>

                <checkboxGroup.Field
                  @format="full"
                  @name="enabled"
                  @title={{i18n "admin.config_areas.flags.form.enabled"}}
                  @type="checkbox"
                  as |field|
                >
                  <field.Control />
                </checkboxGroup.Field>

                <checkboxGroup.Field
                  @format="full"
                  @name="autoActionType"
                  @title={{i18n
                    "admin.config_areas.flags.form.auto_action_type"
                  }}
                  @type="checkbox"
                  as |field|
                >
                  <field.Control />
                </checkboxGroup.Field>
              </form.CheckboxGroup>

              <form.Submit @label="admin.config_areas.flags.form.save" />
            </Form>
          </:content>
        </AdminConfigAreaCard>
      </div>
    </div>
  </template>
}
