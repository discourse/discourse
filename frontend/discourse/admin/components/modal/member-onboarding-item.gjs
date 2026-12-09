import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminMemberOnboardingCategoryDestination from "discourse/admin/components/admin-member-onboarding-category-destination";
import AdminMemberOnboardingTopicDestination from "discourse/admin/components/admin-member-onboarding-topic-destination";
import Form from "discourse/components/form";
import { memberOnboardingLinkTypes } from "discourse/lib/member-onboarding-link-types";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import { i18n } from "discourse-i18n";

function coreLabel(type) {
  return i18n(`admin.config.member_onboarding.links.${type}`);
}

export default class MemberOnboardingItemModal extends Component {
  @service dialog;

  @tracked saving = false;

  #form;

  get linkTypes() {
    return [
      {
        type: "custom",
        label: coreLabel("custom"),
        urlLabel: i18n("admin.config.member_onboarding.fields.url"),
      },
      {
        type: "category",
        label: coreLabel("category"),
        component: AdminMemberOnboardingCategoryDestination,
      },
      {
        type: "topic",
        label: coreLabel("topic"),
        component: AdminMemberOnboardingTopicDestination,
      },
      ...memberOnboardingLinkTypes().map(({ type, label, component }) => ({
        type,
        label: i18n(label),
        component,
      })),
      ...["profile", "notifications", "account"].map((type) => ({
        type,
        label: coreLabel(type),
        fixedUrl: true,
      })),
    ];
  }

  @action
  linkType(type) {
    return this.linkTypes.find((linkType) => linkType.type === type);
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
                  @value={{linkType.type}}
                >{{linkType.label}}</control.Option>
              {{/each}}
            </field.Control>
          </form.Field>
          {{#let (this.linkType data.link_type) as |linkType|}}
            {{#unless linkType.fixedUrl}}
              <form.Field
                @disabled={{this.saving}}
                @format="full"
                @name="url"
                @title={{or linkType.urlLabel linkType.label}}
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
                      @value={{field.value}}
                    />
                  </field.Control>
                {{else}}
                  <field.Control maxlength={{2048}} />
                {{/if}}
              </form.Field>
            {{/unless}}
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
