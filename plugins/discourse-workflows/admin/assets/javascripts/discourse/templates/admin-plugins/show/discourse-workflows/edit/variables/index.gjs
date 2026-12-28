import { i18n } from "discourse-i18n";
import WorkflowVariables from "discourse/plugins/discourse-workflows/admin/components/workflows/variables";

export default <template>
  <WorkflowVariables @workflow={{@controller.model.workflow}} />
</template>
