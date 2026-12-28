import WorkflowSettings from "discourse/plugins/discourse-workflows/admin/components/workflows/settings";

export default <template>
  <WorkflowSettings @workflow={{@controller.model.workflow}} />
</template>
