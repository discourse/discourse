import { withPluginApi } from "discourse/lib/plugin-api";
import lazyComponent from "discourse/plugins/discourse-ai/discourse/lib/lazy-component";

const AiToolArguments = lazyComponent(
  () => import("../../admin/components/workflows/ai-tool-arguments.gjs")
);

export default {
  name: "register-workflow-ai-tool",

  initialize(container) {
    if (!container.lookup("service:site-settings").enable_discourse_workflows) {
      return;
    }

    withPluginApi((api) => {
      api.registerValueTransformer(
        "workflow-field-control",
        ({ value, context }) => {
          if (context.control !== "ai_tool_arguments") {
            return value;
          }

          return { kind: "standalone", renderer: AiToolArguments };
        }
      );
    });
  },
};
