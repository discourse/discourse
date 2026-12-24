import { concat } from "@ember/helper";
import { LinkTo } from "@ember/routing";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import AdminSettingsForm from "discourse/admin/components/admin-settings-form";
import BackButton from "discourse/components/back-button";
import Form from "discourse/components/form";
import SettingDefinitionField from "discourse/components/setting-definition-field";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";
import AiFeaturesList from "../../../../components/ai-features-list.gjs";
import {
  findSetting,
  isSettingVisible,
} from "../../../../lib/site-settings-form.js";

export default <template>
  {{#if @controller.showBackLink}}
    <BackButton
      @label={{@controller.backLink.label}}
      @query={{@controller.backLink.query}}
      @route={{@controller.backLink.route}}
    />
  {{/if}}
  {{#if (@controller.simpleFormFor @model)}}
    {{! A simple form renders as on core's feature tabs, without today's
        config area around it. }}
    <div class="admin-ai-features-edit" data-module-name={{@model.module_name}}>
      {{#unless @controller.inFeature}}
        <h2>
          {{i18n (concat "discourse_ai.features." @model.module_name ".name")}}
        </h2>
      {{/unless}}
      {{#each (array @model) as |editor|}}
        {{#let (@controller.simpleFormFor editor) as |simpleForm|}}
          <AdminSettingsForm
            @groups={{simpleForm.groups}}
            @names={{simpleForm.names}}
          />
        {{/let}}
      {{/each}}
    </div>
  {{else}}
    <div class="admin-config-area">
      <div
        class="admin-config-area__primary-content admin-ai-features-edit"
        data-module-name={{@model.module_name}}
      >
        {{#unless @controller.inFeature}}
          <h2 class="admin-config-area__title">
            {{i18n
              (concat "discourse_ai.features." @model.module_name ".name")
            }}
          </h2>
        {{/unless}}
        {{! Each module gets its own editor block, which keeps its module while
          it is torn down during a hop to another module. }}
        {{#each (array @model) as |editor|}}
          {{#if editor.unavailable}}
            <p class="admin-ai-features-edit__unavailable">
              {{i18n "discourse_ai.features.automation_unavailable"}}
            </p>
          {{else if @controller.isAutomation}}
            <AiFeaturesList
              @expandAll={{true}}
              @modules={{array editor}}
              @onChange={{@controller.refreshModule}}
            />
          {{else if editor.feature_settings.length}}
            <AdminConfigAreaCard>
              <:content>
                <Form
                  class="ai-feature-editor"
                  @data={{editor.formData}}
                  @onRegisterApi={{@controller.onRegisterFormApi}}
                  @onSubmit={{@controller.save}}
                  as |form data|
                >
                  {{#if editor.settingGroups.length}}
                    {{#each editor.settingGroups as |group|}}
                      <form.Section @title={{i18n group.titleKey}}>
                        {{#if group.descriptionKey}}
                          <p class="ai-feature-editor__section-description">
                            {{i18n group.descriptionKey}}
                          </p>
                        {{/if}}
                        {{#each group.settings as |settingName|}}
                          {{#let
                            (findSetting editor.feature_settings settingName)
                            as |setting|
                          }}
                            {{#if
                              (isSettingVisible
                                editor.feature_settings setting data
                              )
                            }}
                              {{#let
                                (@controller.missingChoicesLink setting)
                                as |createLink|
                              }}
                                {{#if createLink}}
                                  <div
                                    class="ai-feature-editor__missing-choices"
                                    data-setting={{setting.setting}}
                                  >
                                    <span
                                      class="ai-feature-editor__missing-choices-label"
                                    >
                                      {{setting.humanized_name}}
                                    </span>
                                    <p>{{i18n createLink.descriptionKey}}</p>
                                    <LinkTo
                                      class={{dConcatClass
                                        "btn btn-small"
                                        (if
                                          @controller.siteSettings.admin_new_navigation
                                          "btn-default"
                                          "btn-primary"
                                        )
                                      }}
                                      @query={{createLink.query}}
                                      @route={{createLink.route}}
                                    >{{i18n createLink.labelKey}}</LinkTo>
                                  </div>
                                {{else}}
                                  <SettingDefinitionField
                                    @definition={{@controller.settingDefinition
                                      setting
                                    }}
                                    @disabled={{setting.disabled}}
                                    @form={{form}}
                                  />
                                {{/if}}
                              {{/let}}
                            {{/if}}
                          {{/let}}
                        {{/each}}
                      </form.Section>
                      {{#if (eq editor.module_name "sentiment")}}
                        {{#if
                          (eq
                            group.key
                            (@controller.sentimentBackendGroup
                              data "decision_model"
                            )
                          )
                        }}
                          <p class="ai-feature-editor__model-change-warning">
                            {{i18n
                              "discourse_ai.features.sentiment.model_change_warning"
                            }}
                          </p>
                          <LinkTo
                            class="ai-feature-editor__decision-models-link"
                            @query={{hash type="decision"}}
                            @route="adminPlugins.show.discourse-ai-models.index"
                          >
                            {{i18n
                              "discourse_ai.features.sentiment.manage_decision_models"
                            }}
                          </LinkTo>
                        {{/if}}
                        {{#if
                          (eq
                            group.key
                            (@controller.sentimentBackendGroup
                              data "classification_model"
                            )
                          )
                        }}
                          <p class="ai-feature-editor__dedicated-description">
                            {{i18n
                              "discourse_ai.features.sentiment.dedicated_description"
                            }}
                            <LinkTo
                              class="ai-feature-editor__dedicated-link"
                              @model="all_results"
                              @query={{hash
                                filter="ai_sentiment_model_configs"
                              }}
                              @route="adminSiteSettingsCategory"
                            >
                              {{i18n
                                "discourse_ai.features.sentiment.configure_dedicated"
                              }}
                            </LinkTo>
                          </p>
                        {{/if}}
                      {{/if}}
                    {{/each}}
                  {{else}}
                    {{#each editor.feature_settings as |setting|}}
                      {{#if
                        (isSettingVisible editor.feature_settings setting data)
                      }}
                        <SettingDefinitionField
                          @definition={{@controller.settingDefinition setting}}
                          @disabled={{setting.disabled}}
                          @form={{form}}
                        />
                      {{/if}}
                    {{/each}}
                  {{/if}}
                  {{#if (@controller.canRescanUncertain data)}}
                    <form.Field
                      @name="rescanUncertain"
                      @title={{i18n
                        "discourse_ai.review_scan.admin.rescan_uncertain"
                        count=@controller.uncertainCount
                      }}
                      @type="checkbox"
                      as |field|
                    >
                      <field.Control>
                        {{i18n
                          "discourse_ai.review_scan.admin.rescan_description"
                        }}
                      </field.Control>
                    </form.Field>
                  {{/if}}
                  <form.Actions>
                    <form.Submit />
                  </form.Actions>
                </Form>
              </:content>
            </AdminConfigAreaCard>

          {{/if}}
        {{/each}}
      </div>
    </div>
  {{/if}}
</template>
