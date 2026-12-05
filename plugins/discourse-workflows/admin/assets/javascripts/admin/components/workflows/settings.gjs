import Component from "@glimmer/component";
import { hash } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { bind } from "discourse/lib/decorators";
import TimezoneInput from "discourse/select-kit/components/timezone-input";
import DSelect from "discourse/ui-kit/select/d-select";
import DSelectTimezone from "discourse/ui-kit/select/recipes/timezones/d-select-timezone";
import { i18n } from "discourse-i18n";
import confirmDeleteWorkflow from "../../lib/workflows/confirm-delete-workflow.js";
import ErrorWorkflowChooser from "./error-workflow-chooser.js";

export default class WorkflowSettings extends Component {
  @service router;
  @service siteSettings;
  @service dialog;
  @service toasts;

  formData = {
    errorWorkflowId: this.args.workflow.errorWorkflowId,
    timezone: this.args.workflow.timezone || "UTC",
  };

  errorWorkflowContent =
    this.args.workflow.errorWorkflowId && this.args.workflow.errorWorkflowName
      ? [
          {
            id: this.args.workflow.errorWorkflowId,
            name: this.args.workflow.errorWorkflowName,
          },
        ]
      : [];

  /** Pages through the workflows that start when another one fails, newest first. */
  @bind
  async loadErrorWorkflows(filter, { cursor, limit }) {
    const { workflows, meta } = await ajax(
      "/admin/plugins/discourse-workflows/workflows.json",
      {
        data: {
          cursor,
          exclude_id: this.args.workflow.id,
          filter: filter || undefined,
          limit,
          trigger_type: "error",
        },
      }
    );

    return {
      options: workflows,
      total: meta.total_rows_workflows,
      cursor: workflows.at(-1)?.id,
    };
  }

  @action
  async deleteWorkflow() {
    await confirmDeleteWorkflow(this.dialog, this.args.workflow, {
      onDeleted: () =>
        this.router.transitionTo("adminPlugins.show.discourse-workflows.index"),
    });
  }

  @action
  async submitForm(name, value, data) {
    try {
      await ajax(
        `/admin/plugins/discourse-workflows/workflows/${this.args.workflow.id}.json`,
        {
          type: "PUT",
          data: {
            workflow: {
              error_workflow_id: data.errorWorkflowId,
              timezone: data.timezone,
            },
          },
        }
      );

      this.toasts.success({
        duration: "short",
        data: { message: i18n("discourse_workflows.settings.saved") },
      });
    } catch (e) {
      popupAjaxError(e);
    }
  }

  <template>
    <Form
      class="workflows-settings"
      @data={{this.formData}}
      @onSet={{this.submitForm}}
      as |form|
    >
      <form.Field
        @description={{i18n
          "discourse_workflows.settings.error_workflow_description"
        }}
        @format="full"
        @name="errorWorkflowId"
        @title={{i18n "discourse_workflows.settings.error_workflow"}}
        @type="custom"
        as |field|
      >
        <field.Control>
          {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
          {{#if this.siteSettings.enable_new_select_controls}}
            <DSelect
              @ariaLabelledBy={{field.labelId}}
              @clearMode="button"
              @describedBy={{field.describedBy}}
              @id={{field.id}}
              @load={{this.loadErrorWorkflows}}
              @onChange={{field.set}}
              @texts={{hash
                placeholder=(i18n
                  "discourse_workflows.settings.error_workflow_none"
                )
              }}
              @value={{field.value}}
              @valueRecords={{this.errorWorkflowContent}}
            />
          {{else}}
            <ErrorWorkflowChooser
              @content={{this.errorWorkflowContent}}
              @onChange={{field.set}}
              @options={{hash
                none="discourse_workflows.settings.error_workflow_none"
                excludeWorkflowId=@workflow.id
              }}
              @value={{field.value}}
            />
          {{/if}}
        </field.Control>
      </form.Field>

      <form.Field
        @description={{i18n
          "discourse_workflows.settings.timezone_description"
        }}
        @format="full"
        @name="timezone"
        @title={{i18n "discourse_workflows.settings.timezone"}}
        @type="custom"
        as |field|
      >
        <field.Control>
          {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
          {{#if this.siteSettings.enable_new_select_controls}}
            <DSelectTimezone
              @ariaRequired={{true}}
              @clearMode="never"
              @describedBy={{field.describedBy}}
              @id={{field.id}}
              @identifier="workflow-timezone"
              @onChange={{field.set}}
              @value={{field.value}}
            />
          {{else}}
            <TimezoneInput @onChange={{field.set}} @value={{field.value}} />
          {{/if}}
        </field.Control>
      </form.Field>

      <form.Emphasis
        @subtitle={{i18n "discourse_workflows.settings.delete_description"}}
        @title={{i18n "discourse_workflows.settings.danger_zone"}}
        @type="error"
      >
        <form.Actions>
          <form.Button
            class="btn-danger"
            @action={{this.deleteWorkflow}}
            @label="discourse_workflows.delete"
          />
        </form.Actions>
      </form.Emphasis>
    </Form>
  </template>
}
