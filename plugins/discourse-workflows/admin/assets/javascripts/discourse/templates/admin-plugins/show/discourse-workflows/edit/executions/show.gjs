import ExecutionDetail from "discourse/plugins/discourse-workflows/admin/components/workflows/executions/detail";

export default <template>
  <ExecutionDetail @execution={{@controller.model}} />
</template>
