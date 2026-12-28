import ExecutionsManager from "discourse/plugins/discourse-workflows/admin/components/workflows/execution/manager";

export default <template>
  <ExecutionsManager @workflowId={{@controller.model.workflow.id}} />
</template>
