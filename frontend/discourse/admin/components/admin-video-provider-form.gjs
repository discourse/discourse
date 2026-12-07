import Component from "@glimmer/component";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { isBlank } from "@ember/utils";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import BackButton from "discourse/components/back-button";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { i18n } from "discourse-i18n";

const RETENTION_POLICIES = [
  "keep_forever",
  "archive_after_days",
  "delete_after_days",
];

const CONTROL_TYPES = {
  boolean: "checkbox",
  integer: "input-number",
};

function findAdapter(adapters, name) {
  return adapters.find((adapter) => adapter.name === name);
}

function adapterLabel(name) {
  return i18n(`admin.config.video.adapters.${name}`, { defaultValue: name });
}

// Adapters can come from plugins, whose settings have no translation here.
function settingTitle(scope, key) {
  return i18n(`admin.config.video.form.${scope}.${key}.title`, {
    defaultValue: key,
  });
}

function settingDescription(scope, key) {
  return i18n(`admin.config.video.form.${scope}.${key}.description`, {
    defaultValue: "",
  });
}

function choiceLabel(key, choice) {
  return i18n(
    `admin.config.video.form.config_fields.${key}.choices.${choice}`,
    {
      defaultValue: choice,
    }
  );
}

function controlType(field) {
  if (field.choices) {
    return "select";
  }
  return CONTROL_TYPES[field.type] || "input";
}

function configValidation(field) {
  const rules = [];
  if (field.required) {
    rules.push("required");
  }
  if (field.type === "integer") {
    rules.push("integer");
  }
  return rules.join("|") || undefined;
}

function isUrl(value) {
  try {
    return Boolean(new URL(value));
  } catch {
    return false;
  }
}

// The built-in URL rule also rejects a blank value, and some URLs are optional.
function validateConfig(field, name, value, { addError }) {
  if (field.type === "url" && !isBlank(value) && !isUrl(value)) {
    addError(name, {
      title: settingTitle("config_fields", field.key),
      message: i18n("form_kit.errors.invalid_url"),
    });
  }
}

export default class AdminVideoProviderForm extends Component {
  @service router;
  @service toasts;

  formData = {
    name: this.args.provider.name,
    adapter: this.args.provider.adapter,
    enabled: this.args.provider.enabled,
    is_default: this.args.provider.is_default,
    config: this.#configFor(this.args.provider.adapter),
    credentials: {},
    source_retention_policy: this.args.provider.source_retention_policy,
    source_retention_days: this.args.provider.source_retention_days ?? 7,
    backup_to_store: this.args.provider.backup_to_store,
    monthly_encoded_minutes:
      this.args.provider.credit_allocation?.monthly_encoded_minutes ?? 0,
  };

  get isEditing() {
    return Boolean(this.args.provider.id);
  }

  get retentionPolicies() {
    return RETENTION_POLICIES;
  }

  @action
  credentialIsStored(adapterName, key) {
    return (
      adapterName === this.args.provider.adapter &&
      this.args.provider.configured_credential_keys.includes(key)
    );
  }

  @action
  credentialValidation(adapterName, credential) {
    const mustEnter =
      credential.required &&
      !this.credentialIsStored(adapterName, credential.key);
    return mustEnter ? "required" : undefined;
  }

  @action
  async save(data) {
    const keepsOriginals = data.source_retention_policy === "keep_forever";
    const payload = {
      video_provider: {
        name: data.name,
        adapter: data.adapter,
        enabled: data.enabled,
        is_default: data.is_default,
        config: data.config,
        credentials: data.credentials,
        source_retention_policy: data.source_retention_policy,
        source_retention_days: keepsOriginals
          ? null
          : Number(data.source_retention_days),
        backup_to_store: data.backup_to_store,
        credit_allocation: {
          monthly_encoded_minutes: Number(data.monthly_encoded_minutes) || 0,
        },
      },
    };

    try {
      const id = this.args.provider.id;
      await ajax(`/admin/config/video/providers${id ? `/${id}` : ""}`, {
        type: id ? "PUT" : "POST",
        contentType: "application/json",
        data: JSON.stringify(payload),
      });

      this.toasts.success({
        duration: "short",
        data: { message: i18n("admin.config.video.saved") },
      });
      this.router.transitionTo("adminConfig.video.index");
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  setAdapter(adapterName, { set }) {
    set("adapter", adapterName);
    set("config", this.#configFor(adapterName));
    set("credentials", {});
  }

  #configFor(adapterName) {
    const adapter = findAdapter(this.args.adapters, adapterName);
    const saved =
      adapterName === this.args.provider.adapter
        ? this.args.provider.config
        : {};
    const config = {};

    for (const field of adapter?.config_schema || []) {
      const value = saved[field.key] ?? field.default;
      config[field.key] = Array.isArray(value) ? value.join(", ") : value;
    }
    return config;
  }

  <template>
    <BackButton
      @label="admin.config.video.back"
      @route="adminConfig.video.index"
    />

    <div class="admin-config-area">
      <div class="admin-config-area__primary-content admin-video-provider-form">
        <AdminConfigAreaCard
          @heading={{if
            this.isEditing
            "admin.config.video.edit_provider"
            "admin.config.video.add_provider"
          }}
        >
          <:content>
            <Form
              @data={{this.formData}}
              @onSubmit={{this.save}}
              as |form data|
            >
              <form.Field
                @format="large"
                @name="name"
                @title={{i18n "admin.config.video.form.name"}}
                @type="input"
                @validation="required|length:1,100"
                as |field|
              >
                <field.Control />
              </form.Field>

              {{#let (findAdapter @adapters data.adapter) as |adapter|}}
                <form.Field
                  @disabled={{@provider.seeded}}
                  @format="large"
                  @helpText={{i18n
                    (concat
                      "admin.config.video.form.storage_modes."
                      adapter.storage_mode
                    )
                  }}
                  @name="adapter"
                  @onSet={{this.setAdapter}}
                  @title={{i18n "admin.config.video.form.adapter"}}
                  @type="select"
                  @validation="required"
                  as |field|
                >
                  <field.Control @includeNone={{false}} as |select|>
                    {{#each @adapters as |option|}}
                      <select.Option @value={{option.name}}>
                        {{adapterLabel option.name}}
                      </select.Option>
                    {{/each}}
                  </field.Control>
                </form.Field>

                <form.CheckboxGroup as |group|>
                  <group.Field
                    @name="enabled"
                    @title={{i18n "admin.config.video.form.enabled"}}
                    @type="checkbox"
                    as |field|
                  >
                    <field.Control />
                  </group.Field>
                  <group.Field
                    @name="is_default"
                    @title={{i18n "admin.config.video.form.is_default"}}
                    @type="checkbox"
                    as |field|
                  >
                    <field.Control />
                  </group.Field>
                </form.CheckboxGroup>

                {{! Fields are rebuilt when the adapter changes, so none carries over. }}
                {{#each (array adapter) key="name" as |current|}}
                  {{#if current.config_schema.length}}
                    <form.Section
                      @title={{i18n "admin.config.video.form.provider_config"}}
                    >
                      <form.Object @name="config" as |object|>
                        {{#each current.config_schema key="key" as |setting|}}
                          <object.Field
                            @description={{settingDescription
                              "config_fields"
                              setting.key
                            }}
                            @format="large"
                            @name={{setting.key}}
                            @title={{settingTitle "config_fields" setting.key}}
                            @type={{controlType setting}}
                            @validate={{fn validateConfig setting}}
                            @validation={{configValidation setting}}
                            as |field|
                          >
                            {{#if setting.choices}}
                              <field.Control @includeNone={{false}} as |select|>
                                {{#each setting.choices as |choice|}}
                                  <select.Option @value={{choice}}>
                                    {{choiceLabel setting.key choice}}
                                  </select.Option>
                                {{/each}}
                              </field.Control>
                            {{else}}
                              <field.Control />
                            {{/if}}
                          </object.Field>
                        {{/each}}
                      </form.Object>
                    </form.Section>
                  {{/if}}

                  {{#unless @provider.seeded}}
                    {{#if current.capabilities.webhooks}}
                      {{! A provider has an address once it is saved. }}
                      {{#if @provider.webhook_url}}
                        <form.Container
                          class="admin-video-provider-form__webhook-url"
                          @format="large"
                          @subtitle={{i18n
                            "admin.config.video.form.webhook_url_description"
                          }}
                          @title={{i18n "admin.config.video.form.webhook_url"}}
                        >
                          <code>{{@provider.webhook_url}}</code>
                        </form.Container>
                      {{/if}}
                    {{/if}}

                    {{#if current.credential_fields.length}}
                      <form.Section
                        @title={{i18n "admin.config.video.form.credentials"}}
                      >
                        <form.Object @name="credentials" as |object|>
                          {{#each
                            current.credential_fields key="key"
                            as |credential|
                          }}
                            <object.Field
                              @description={{settingDescription
                                "credential_fields"
                                credential.key
                              }}
                              @format="large"
                              @helpText={{if
                                (this.credentialIsStored
                                  current.name credential.key
                                )
                                (i18n
                                  "admin.config.video.form.leave_blank_to_keep"
                                )
                              }}
                              @name={{credential.key}}
                              @title={{settingTitle
                                "credential_fields"
                                credential.key
                              }}
                              @type={{if credential.secret "password" "input"}}
                              @validation={{this.credentialValidation
                                current.name
                                credential
                              }}
                              as |field|
                            >
                              <field.Control />
                            </object.Field>
                          {{/each}}
                        </form.Object>
                      </form.Section>
                    {{/if}}
                  {{/unless}}
                {{/each}}

                <form.Section
                  @title={{i18n "admin.config.video.form.lifecycle"}}
                >
                  <form.Field
                    @format="large"
                    @name="source_retention_policy"
                    @title={{i18n
                      "admin.config.video.form.source_retention_policy"
                    }}
                    @type="select"
                    @validation="required"
                    as |field|
                  >
                    <field.Control @includeNone={{false}} as |select|>
                      {{#each this.retentionPolicies as |policy|}}
                        <select.Option @value={{policy}}>
                          {{i18n
                            (concat
                              "admin.config.video.form.retention_policies."
                              policy
                            )
                          }}
                        </select.Option>
                      {{/each}}
                    </field.Control>
                  </form.Field>

                  {{#unless (eq data.source_retention_policy "keep_forever")}}
                    <form.Field
                      @format="small"
                      @labelFormat="large"
                      @name="source_retention_days"
                      @title={{i18n
                        "admin.config.video.form.source_retention_days"
                      }}
                      @type="input-number"
                      @validation="required|integer"
                      as |field|
                    >
                      <field.Control min="0" />
                    </form.Field>
                  {{/unless}}

                  {{#if (eq adapter.storage_mode "provider_managed")}}
                    <form.Field
                      @format="large"
                      @name="backup_to_store"
                      @title={{i18n "admin.config.video.form.backup_to_store"}}
                      @type="checkbox"
                      as |field|
                    >
                      <field.Control />
                    </form.Field>
                  {{/if}}

                  <form.Field
                    @description={{i18n
                      "admin.config.video.form.monthly_encoded_minutes_description"
                    }}
                    @format="small"
                    @labelFormat="large"
                    @name="monthly_encoded_minutes"
                    @title={{i18n
                      "admin.config.video.form.monthly_encoded_minutes"
                    }}
                    @type="input-number"
                    @validation="integer"
                    as |field|
                  >
                    <field.Control min="0" />
                  </form.Field>
                </form.Section>
              {{/let}}

              <form.Actions>
                <form.Submit @label="save" />
              </form.Actions>
            </Form>
          </:content>
        </AdminConfigAreaCard>
      </div>
    </div>
  </template>
}
