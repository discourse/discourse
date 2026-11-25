import WorkflowsChatLaunch from "../components/workflows-chat-launch.gjs";

export default <template>
  <WorkflowsChatLaunch
    @triggerNodeId={{@model.triggerNodeId}}
    @workflowId={{@model.workflowId}}
  />
</template>
