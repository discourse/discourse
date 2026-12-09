import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminMemberOnboardingDestination from "discourse/admin/components/admin-member-onboarding-destination";
import Form from "discourse/components/form";
import { memberOnboardingLinkTypes } from "discourse/lib/member-onboarding-link-types";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import { i18n } from "discourse-i18n";

export default class MemberOnboardingItemModal extends Component {
  @service dialog;

  @tracked saving = false;

  #form;

  get linkTypes() {
    const coreType = (value, component) => {
      const label = i18n(`admin.config.member_onboarding.links.${value}`);
      return { value, label, urlLabel: label, component };
    };
    const settingsType = (value) => ({
      value,
      label: i18n(`admin.config.member_onboarding.links.${value}`),
    });

    return [
      {
        ...coreType("custom"),
        urlLabel: i18n("admin.config.member_onboarding.fields.url"),
      },
      coreType("category", AdminMemberOnboardingDestination),
      coreType("topic", AdminMemberOnboardingDestination),
      ...memberOnboardingLinkTypes().map(({ type, label, component }) => ({
        value: type,
        label: i18n(label),
        urlLabel: i18n(label),
        component,
      })),
      settingsType("profile"),
      settingsType("notifications"),
      settingsType("account"),
    ];
  }

  @action
  linkType(value) {
    return this.linkTypes.find((linkType) => linkType.value === value);
  }

  @action
  registerForm(api) {
    this.#form = api;
  }

  @action
  changeLinkType(value, { set }) {
    set("link_type", value);
    set("url", "");
  }

  @action
  async beforeClose() {
    if (this.saving) {
      return false;
    }
    return (
      !this.#form?.isDirty ||
      (await this.dialog.yesNoConfirm({
        message: i18n("form_kit.dirty_form"),
      }))
    );
  }

  @action
  async cancel() {
    if (await this.beforeClose()) {
      this.args.closeModal();
    }
  }

  @action
  async save(draft) {
    this.saving = true;
    try {
      if (await this.args.model.onSave(draft)) {
        this.args.closeModal();
      }
    } finally {
      this.saving = false;
    }
  }

  <template>
    <DModal
      class="admin-member-onboarding-editor"
      ...attributes
      @beforeClose={{this.beforeClose}}
      @closeModal={{@closeModal}}
      @dismissable={{not this.saving}}
      @title={{i18n @model.title}}
    >
      <:body>
        <Form
          class="admin-member-onboarding__editor"
          @commitOnSubmit={{false}}
          @data={{@model.item}}
          @onRegisterApi={{this.registerForm}}
          @onSubmit={{this.save}}
          as |form data|
        >
          <form.Field
            @disabled={{this.saving}}
            @format="full"
            @name="title"
            @title={{i18n "admin.config.member_onboarding.fields.title"}}
            @type="input"
            @validation="required"
            as |field|
          >
            <field.Control maxlength={{120}} />
          </form.Field>
          <form.Field
            @disabled={{this.saving}}
            @format="full"
            @name="description"
            @title={{i18n "admin.config.member_onboarding.fields.description"}}
            @type="textarea"
            as |field|
          >
            <field.Control maxlength={{1000}} />
          </form.Field>
          <form.Field
            @disabled={{this.saving}}
            @format="full"
            @name="link_type"
            @onSet={{this.changeLinkType}}
            @title={{i18n "admin.config.member_onboarding.fields.link_type"}}
            @type="select"
            @validation="required"
            as |field|
          >
            <field.Control as |control|>
              {{#each this.linkTypes as |linkType|}}
                <control.Option
                  @value={{linkType.value}}
                >{{linkType.label}}</control.Option>
              {{/each}}
            </field.Control>
          </form.Field>
          {{#let (this.linkType data.link_type) as |linkType|}}
            {{#if linkType.urlLabel}}
              <form.Field
                @disabled={{this.saving}}
                @format="full"
                @name="url"
                @title={{linkType.urlLabel}}
                @type={{if linkType.component "custom" "input"}}
                @validation="required"
                as |field|
              >
                {{#if linkType.component}}
                  <field.Control>
                    <linkType.component
                      @disabled={{field.disabled}}
                      @id={{field.id}}
                      @onChange={{field.set}}
                      @type={{data.link_type}}
                      @value={{field.value}}
                    />
                  </field.Control>
                {{else}}
                  <field.Control maxlength={{2048}} />
                {{/if}}
              </form.Field>
            {{/if}}
          {{/let}}
          <form.Field
            @disabled={{this.saving}}
            @format="full"
            @name="button_text"
            @title={{i18n "admin.config.member_onboarding.fields.button_text"}}
            @type="input"
            @validation="required"
            as |field|
          >
            <field.Control maxlength={{80}} />
          </form.Field>
          <div class="admin-member-onboarding__actions">
            <form.Submit
              @disabled={{this.saving}}
              @label="admin.config.member_onboarding.save_item"
            />
            <DButton
              class="btn-default"
              @action={{this.cancel}}
              @disabled={{this.saving}}
              @label="cancel"
            />
          </div>
        </Form>
      </:body>
    </DModal>
  </template>
}
