import Component from "@glimmer/component";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import GroupChooser from "discourse/select-kit/components/group-chooser";
import DSelectGroup from "discourse/ui-kit/select/recipes/groups/d-select-group";
import { i18n } from "discourse-i18n";
import AiLlmSelector from "discourse/plugins/discourse-ai/discourse/components/ai-llm-selector";
import { externalAgentText as t } from "../lib/external-ai-agent.js";

export const ExternalAgentIdentity = <template>
  <@form.Field
    @format="large"
    @name="name"
    @onSet={{@onNameChange}}
    @title={{i18n "discourse_ai.ai_agent.name"}}
    @type="input"
    @validation="required|length:1,100"
    as |field|
  >
    <field.Control />
  </@form.Field>
  <@form.Field
    @format="large"
    @name="description"
    @title={{i18n "discourse_ai.ai_agent.description"}}
    @tooltip={{t "description_help"}}
    @type="textarea"
    @validation="required|length:1,2000"
    as |field|
  >
    <field.Control />
  </@form.Field>
</template>;

export class ExternalAgentOptions extends Component {
  @service siteSettings;

  <template>
    <@form.Section @subtitle={{t "access_description"}} @title={{t "access"}}>
      <@form.Field
        @format="large"
        @name="allowed_group_ids"
        @title={{i18n "discourse_ai.ai_agent.allowed_groups"}}
        @type="custom"
        as |field|
      >
        <field.Control>
          {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
          {{#if this.siteSettings.enable_new_select_controls}}
            <DSelectGroup
              @ariaLabelledBy={{field.labelId}}
              @describedBy={{field.describedBy}}
              @id={{field.id}}
              @invalid={{if field.error true false}}
              @multiple={{true}}
              @onChange={{field.set}}
              @options={{@groups}}
              @value={{field.value}}
            />
          {{else}}
            <GroupChooser
              @content={{@groups}}
              @onChange={{field.set}}
              @value={{field.value}}
            />
          {{/if}}
        </field.Control>
      </@form.Field>
    </@form.Section>

    <@form.Section @title={{t "titles"}}>
      {{#if @llms.length}}
        <@form.Field
          @format="large"
          @name="generate_titles"
          @showTitle={{false}}
          @title={{t "generate_titles"}}
          @type="checkbox"
          as |field|
        >
          <field.Control />
        </@form.Field>
        {{#if @generateTitles}}
          <@form.Field
            @format="large"
            @name="title_llm_model_id"
            @title={{t "title_model"}}
            @type="custom"
            @validation="required"
            as |field|
          >
            <field.Control>
              <AiLlmSelector
                @field={{field}}
                @llms={{@llms}}
                @onChange={{field.set}}
                @value={{field.value}}
              />
            </field.Control>
          </@form.Field>
        {{/if}}
      {{else}}
        <p>{{t "titles_no_models"}}
          <LinkTo @route="adminPlugins.show.discourse-ai-models.new">{{t
              "add_model"
            }}</LinkTo></p>
      {{/if}}
    </@form.Section>
  </template>
}
