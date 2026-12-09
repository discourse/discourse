import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import { getAbsoluteURL } from "discourse/lib/get-url";
import { clipboardCopy } from "discourse/lib/utilities";
import DButton from "discourse/ui-kit/d-button";
import { externalAgentText as t } from "../lib/external-ai-agent.js";

export default class AiExternalAgentInstructions extends Component {
  @service toasts;

  get text() {
    const { name, user, user_id } = this.args.agent;
    return t("instructions.text", {
      name,
      base_url: getAbsoluteURL(""),
      username: user?.username ?? t("instructions.username_placeholder"),
      user_id: user_id ?? t("instructions.user_id_placeholder"),
    });
  }

  @action
  async copyInstructions() {
    try {
      await clipboardCopy(this.text);
      this.toasts.success({
        data: { message: t("instructions.copied") },
        duration: "short",
      });
    } catch {
      this.toasts.error({
        data: { message: t("instructions.copy_failed") },
        duration: "short",
      });
    }
  }

  <template>
    <AdminConfigAreaCard
      class="ai-external-agent-instructions"
      ...attributes
      @collapsable={{true}}
      @collapsed={{true}}
      @description="discourse_ai.ai_agent.external.instructions.description"
      @heading="discourse_ai.ai_agent.external.instructions.title"
    >
      <:headerAction>
        <DButton
          class="ai-external-agent-instructions__copy btn-default"
          @action={{this.copyInstructions}}
          @icon="copy"
          @immediate={{true}}
          @label="discourse_ai.ai_agent.external.instructions.copy"
        />
      </:headerAction>
      <:content>
        <pre class="ai-external-agent-instructions__text"><code
          >{{this.text}}</code></pre>
      </:content>
    </AdminConfigAreaCard>
  </template>
}
