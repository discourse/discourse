import Component from "@glimmer/component";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import BackButton from "discourse/components/back-button";
import CodeEditor from "discourse/components/code-editor";
import DSegmentedControl from "discourse/components/d-segmented-control";
import GroupChooser from "discourse/select-kit/components/group-chooser";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DResizeSeparator from "discourse/ui-kit/d-resize-separator";
import DTextField from "discourse/ui-kit/d-text-field";
import DTextarea from "discourse/ui-kit/d-textarea";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelectGroup from "discourse/ui-kit/select/recipes/groups/d-select-group";
import { i18n } from "discourse-i18n";
import CodeView from "discourse/plugins/discourse-data-explorer/discourse/components/code-view";
import ExplorerSchema from "discourse/plugins/discourse-data-explorer/discourse/components/explorer-schema";
import ParamInputForm from "discourse/plugins/discourse-data-explorer/discourse/components/param-input-form";
import QueryAiPrompt from "discourse/plugins/discourse-data-explorer/discourse/components/query-ai-prompt";
import QueryModeSwitch from "discourse/plugins/discourse-data-explorer/discourse/components/query-mode-switch";
import QueryResultDownloadButtons from "discourse/plugins/discourse-data-explorer/discourse/components/query-result-download-buttons";
import QueryResultsWrapper from "discourse/plugins/discourse-data-explorer/discourse/components/query-results-wrapper";
import QueryRunSplitButton from "discourse/plugins/discourse-data-explorer/discourse/components/query-run-split-button";
import QueryTagChooser from "discourse/plugins/discourse-data-explorer/discourse/components/query-tag-chooser";

const PaneSeparator = <template>
  <DResizeSeparator
    class="grippie"
    @axis="vertical"
    @label={{i18n "explorer.resize_editor"}}
    @max={{@controller.maxPaneHeight}}
    @measure={{@controller.panesFor}}
    @onResize={{@controller.onPaneResize}}
    @side="start"
  />
</template>;

export default class QueriesEdit extends Component {
  get showDestroyQuery() {
    return this.args.controller.model?.id > -1;
  }

  <template>
    <div class="admin-detail">
      <div class="query-edit__top-bar">
        <BackButton
          @label="explorer.back_to_queries"
          @route="adminPlugins.show.explorer.index"
        />

        {{#if @controller.aiQueriesEnabled}}
          <QueryModeSwitch
            @editDisabled={{@controller.editDisabled}}
            @onChange={{@controller.setMode}}
            @value={{@controller.mode}}
          />
        {{/if}}
      </div>

      <div class="query-edit {{if @controller.editingName 'editing'}}">
        {{#if @controller.editingName}}
          <div class="name">
            <DButton
              class="btn-default previous"
              @action={{@controller.exitEdit}}
              @icon="xmark"
            />
            <div class="name-text-field">
              <DTextField
                @onChange={{@controller.setDirty}}
                @value={{@controller.model.name}}
              />
            </div>
          </div>

          <div class="desc">
            <DTextarea
              @input={{@controller.setDirty}}
              @placeholder={{i18n "explorer.description_placeholder"}}
              @value={{@controller.model.description}}
            />
          </div>
        {{else}}
          <div class="name">
            <h1 class="query-name-display">
              <span>{{@controller.model.name}}</span>
            </h1>
            {{#unless @controller.editDisabled}}
              <DButton
                class="edit-query-name btn-transparent"
                @action={{@controller.editName}}
                @icon="pencil"
              />
            {{/unless}}
          </div>

          <div class="desc">{{@controller.model.description}}</div>
        {{/if}}

        {{#unless @controller.model.destroyed}}
          <AdminConfigAreaCard
            class="query-edit__details"
            @heading="explorer.query_details"
          >
            <:content>
              <div class="query-edit__metadata-fields">
                <div class="query-edit__metadata-field">
                  <span
                    class="query-edit__metadata-label"
                    id="query-edit-allow-groups-label"
                  >
                    {{i18n "explorer.allow_groups"}}
                  </span>
                  {{! TODO (select-kit-replacement-cleanup) }}
                  {{#if @controller.siteSettings.enable_new_select_controls}}
                    <DSelectGroup
                      @ariaLabelledBy="query-edit-allow-groups-label"
                      @multiple={{true}}
                      @onChange={{@controller.updateGroupIds}}
                      @options={{@controller.groupOptions}}
                      @value={{@controller.model.group_ids}}
                    />
                  {{else}}
                    {{! TODO (select-kit-replacement-cleanup) }}
                    <GroupChooser
                      @content={{@controller.groupOptions}}
                      @onChange={{@controller.updateGroupIds}}
                      @value={{@controller.model.group_ids}}
                    />
                  {{/if}}
                </div>

                <div class="query-edit__metadata-field">
                  <span
                    class="query-edit__metadata-label"
                    id="query-edit-tags-label"
                  >
                    {{i18n "explorer.query_tags"}}
                  </span>
                  <QueryTagChooser
                    @ariaLabelledBy="query-edit-tags-label"
                    @automaticTags={{@controller.model.automatic_tags}}
                    @availableTags={{@controller.availableTags}}
                    @onChange={{@controller.updateTags}}
                    @value={{@controller.model.tags}}
                  />
                </div>
              </div>
            </:content>
          </AdminConfigAreaCard>
        {{/unless}}

        {{#if (eq @controller.mode "ai")}}
          <QueryAiPrompt
            @disabled={{@controller.aiGenerating}}
            @generating={{@controller.aiGenerating}}
            @onChange={{@controller.updateAiPrompt}}
            @onRegenerate={{@controller.regenerate}}
            @regenerateDisabled={{@controller.regenerateDisabled}}
            @value={{@controller.aiPrompt}}
          >
            {{#if @controller.previewing}}
              <span class="query-ai-prompt__notice">
                {{dIcon "triangle-exclamation"}}
                {{i18n "explorer.unsaved_result_notice"}}
              </span>
            {{/if}}
          </QueryAiPrompt>
        {{else}}
          <div class="query-editor {{if @controller.hideSchema 'no-schema'}}">
            <div class="query-editor__header">
              <h3 class="query-editor__label">{{i18n "explorer.sql_label"}}</h3>
            </div>

            {{#if @controller.editingQuery}}
              <div class="panels-flex query-editor__panes">
                <div class="editor-panel">
                  <CodeEditor
                    @disabled={{@controller.editorDisabled}}
                    @language="sql"
                    @languageOptions={{@controller.sqlLanguageOptions}}
                    @onChange={{@controller.updateSql}}
                    @onSave={{@controller.save}}
                    @onSubmit={{@controller.run}}
                    @value={{@controller.model.sql}}
                  />
                </div>

                <div class="right-panel">
                  <ExplorerSchema
                    @hideSchema={{@controller.hideSchema}}
                    @schema={{@controller.schema}}
                    @updateHideSchema={{@controller.updateHideSchema}}
                  />
                </div>
              </div>

              <PaneSeparator @controller={{@controller}} />
            {{else}}
              <div class="sql">
                <CodeView
                  @codeClass="sql"
                  @setDirty={{@controller.setDirty}}
                  @value={{@controller.model.sql}}
                />
              </div>
            {{/if}}
          </div>
        {{/if}}

        {{#if @controller.model.is_default}}
          <div class="default-query-notice alert alert-info">{{i18n
              "explorer.default_query_notice"
            }}</div>
        {{/if}}
      </div>

      {{#if @controller.model.hasParams}}
        <form class="query-params-block" {{on "submit" @controller.run}}>
          <ParamInputForm
            @initialValues={{@controller.parsedParams}}
            @onRegisterApi={{@controller.onRegisterApi}}
            @paramInfo={{@controller.model.param_info}}
          />
        </form>
      {{/if}}

      <div class="query-action-bar">
        <div class="query-action-bar__left">
          <QueryRunSplitButton
            @disabled={{@controller.runDisabled}}
            @label={{@controller.runButtonLabel}}
            @onRun={{@controller.run}}
          />
          {{#if @controller.editingQuery}}
            <DButton
              class="btn-discard-query"
              @action={{@controller.discard}}
              @disabled={{@controller.saveDisabled}}
              @icon="arrow-rotate-left"
              @label="explorer.undo"
            />
            <DButton
              class="btn-transparent query-action-bar__history"
              @disabled={{@controller.actionsBusy}}
              @icon="clock-rotate-left"
              @label="explorer.history.label"
              @route="adminPlugins.show.explorer.edit.history"
              @routeModels={{@controller.model.id}}
            />
            <DButton
              class="btn-transparent query-action-bar__help"
              @action={{@controller.showHelpModal}}
              @disabled={{@controller.actionsBusy}}
              @icon="circle-question"
              @label="explorer.help.label"
            />
          {{/if}}
        </div>

        <div class="query-action-bar__right">
          {{#if (or @controller.hasResults (eq @controller.mode "ai"))}}
            <DSegmentedControl
              class="query-results-modes"
              @items={{@controller.viewItems}}
              @name="query-result-view"
              @onSelect={{@controller.setView}}
              @translatedLabel={{i18n "explorer.view.label"}}
              @value={{@controller.view}}
            />
          {{/if}}
          {{#if @controller.showDashboardToggle}}
            <DButton
              class="btn-default query-action-bar__dashboard-toggle"
              @action={{@controller.toggleDashboard}}
              @disabled={{@controller.dashboardToggleDisabled}}
              @icon={{@controller.dashboardToggleIcon}}
              @isLoading={{@controller.dashboardBusy}}
              @label={{@controller.dashboardToggleLabel}}
              @translatedTitle={{@controller.dashboardToggleTitle}}
            />
          {{/if}}
          <QueryResultDownloadButtons
            @content={{unless @controller.previewing @controller.results}}
            @includeQueryExport={{true}}
            @query={{@controller.model}}
          />

          {{#if @controller.model.destroyed}}
            <DButton
              @action={{@controller.recover}}
              @disabled={{@controller.actionsBusy}}
              @icon="arrow-rotate-left"
              @label="explorer.recover"
            />
          {{else if this.showDestroyQuery}}
            <DButton
              class="btn-danger"
              @action={{@controller.confirmDestroyQuery}}
              @disabled={{@controller.actionsBusy}}
              @icon="trash-can"
              @label="explorer.delete"
            />
          {{/if}}
        </div>
      </div>

      <div hidden {{didInsert @controller.runOnLoad}}></div>

      <DConditionalLoadingSpinner @condition={{@controller.loading}} />

      {{#if (and (eq @controller.mode "ai") (eq @controller.view "sql"))}}
        <div class="query-editor {{if @controller.hideSchema 'no-schema'}}">
          <div class="query-editor__header">
            <h3 class="query-editor__label">{{i18n "explorer.sql_label"}}</h3>
          </div>

          {{#if @controller.editingQuery}}
            <div class="panels-flex query-editor__panes">
              <div class="editor-panel">
                <CodeEditor
                  @disabled={{@controller.editorDisabled}}
                  @language="sql"
                  @languageOptions={{@controller.sqlLanguageOptions}}
                  @onChange={{@controller.updateSql}}
                  @onSave={{@controller.save}}
                  @onSubmit={{@controller.run}}
                  @value={{@controller.model.sql}}
                />
              </div>

              <div class="right-panel">
                <ExplorerSchema
                  @hideSchema={{@controller.hideSchema}}
                  @schema={{@controller.schema}}
                  @updateHideSchema={{@controller.updateHideSchema}}
                />
              </div>
            </div>

            <PaneSeparator @controller={{@controller}} />
          {{else}}
            <div class="sql">
              <CodeView
                @codeClass="sql"
                @setDirty={{@controller.setDirty}}
                @value={{@controller.model.sql}}
              />
            </div>
          {{/if}}
        </div>
      {{/if}}

      {{#if (neq @controller.view "sql")}}
        <QueryResultsWrapper
          @cachedAt={{@controller.cachedAt}}
          @content={{@controller.results}}
          @hideHeaderActions={{true}}
          @onSetView={{@controller.setView}}
          @query={{@controller.model}}
          @results={{@controller.results}}
          @showResults={{@controller.showResults}}
          @view={{@controller.view}}
        />
      {{/if}}
    </div>
  </template>
}
