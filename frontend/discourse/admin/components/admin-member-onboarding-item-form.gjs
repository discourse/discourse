import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import AdminMemberOnboardingCategoryDestination from "discourse/admin/components/admin-member-onboarding-category-destination";
import AdminMemberOnboardingTopicDestination from "discourse/admin/components/admin-member-onboarding-topic-destination";
import BackButton from "discourse/components/back-button";
import Form from "discourse/components/form";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { memberOnboardingLinkTypes } from "discourse/lib/member-onboarding-link-types";
import { i18n } from "discourse-i18n";

function coreLabel(type) {
  return i18n(`admin.config.member_onboarding.links.${type}`);
}

export default class AdminMemberOnboardingItemForm extends Component {
  @service router;
  @service toasts;

  @cached
  get formData() {
    return this.args.item
      ? { ...this.args.item }
      : {
          title: "",
          description: "",
          link_type: "custom",
          url: "",
          button_text: "",
        };
  }

  get heading() {
    return this.args.item
      ? "admin.config.member_onboarding.edit_item"
      : "admin.config.member_onboarding.add_item";
  }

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
  changeLinkType(value, { set }) {
    set("link_type", value);
    set("url", "");
  }

  @action
  async save(item) {
    const { configuration } = this.args;
    const items = this.args.item
      ? configuration.items.map((existing) =>
          existing.id === item.id ? item : existing
        )
      : [...configuration.items, item];

    try {
      await configuration.save(items);
      this.toasts.success({
        key: "member-onboarding-checklist-saved",
        duration: "short",
        data: { message: i18n("admin.config.member_onboarding.saved") },
      });
      this.router.transitionTo("adminConfig.memberOnboarding");
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <BackButton
      @label="admin.config.member_onboarding.back"
      @route="adminConfig.memberOnboarding"
    />
    <div class="admin-config-area">
      <div
        class="admin-config-area__primary-content admin-member-onboarding-item-form"
      >
        <AdminConfigAreaCard @heading={{this.heading}}>
          <:content>
            <Form
              @data={{this.formData}}
              @onSubmit={{this.save}}
              as |form data|
            >
              <form.Field
                @format="large"
                @name="title"
                @title={{i18n "admin.config.member_onboarding.fields.title"}}
                @type="input"
                @validation="required"
                as |field|
              >
                <field.Control maxlength={{120}} />
              </form.Field>
              <form.Field
                @format="large"
                @name="description"
                @title={{i18n
                  "admin.config.member_onboarding.fields.description"
                }}
                @type="textarea"
                as |field|
              >
                <field.Control maxlength={{1000}} />
              </form.Field>
              <form.Field
                @format="large"
                @name="link_type"
                @onSet={{this.changeLinkType}}
                @title={{i18n
                  "admin.config.member_onboarding.fields.link_type"
                }}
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
                    @format="large"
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
                @format="large"
                @name="button_text"
                @title={{i18n
                  "admin.config.member_onboarding.fields.button_text"
                }}
                @type="input"
                @validation="required"
                as |field|
              >
                <field.Control maxlength={{80}} />
              </form.Field>
              <form.Submit @label="admin.config.member_onboarding.save_item" />
            </Form>
          </:content>
        </AdminConfigAreaCard>
      </div>
    </div>
  </template>
}
