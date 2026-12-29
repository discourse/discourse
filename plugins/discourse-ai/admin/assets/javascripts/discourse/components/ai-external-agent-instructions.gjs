import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { getAbsoluteURL } from "discourse/lib/get-url";
import { clipboardCopy } from "discourse/lib/utilities";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import {
  AGENTS_API,
  externalAgentText as t,
} from "../lib/external-ai-agent.js";
import SetupRow from "./ai-external-agent-setup-row.gjs";

const InstructionsModal = <template>
  <DModal
    class="ai-external-agent-instructions-modal"
    @autofocus="close"
    @closeModal={{@closeModal}}
    @title={{t "instructions.title"}}
  >
    <:body>
      <pre class="ai-external-agent-instructions-modal__text"><code
        >{{@model.text}}</code></pre>
    </:body>
    <:footer>
      <DButton
        class="btn-primary"
        @action={{fn @model.copyInstructions @model.text}}
        @icon="copy"
        @immediate={{true}}
        @label="discourse_ai.ai_agent.external.instructions.copy"
      />
    </:footer>
  </DModal>
</template>;

export default class AiExternalAgentInstructions extends Component {
  @service modal;
  @service toasts;

  @tracked copiedAgentId = null;

  get instructionsCopied() {
    return (
      this.args.agent.setup.instructions_copied ||
      this.copiedAgentId === this.args.agent.id
    );
  }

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
  async copyInstructions(text) {
    const { id } = this.args.agent;
    const alreadyCopied = this.instructionsCopied;
    try {
      await clipboardCopy(text);
    } catch {
      this.toasts.error({
        data: { message: t("instructions.copy_failed") },
        duration: "short",
      });
      return;
    }
    if (!alreadyCopied) {
      try {
        await ajax(`${AGENTS_API}/${id}/instructions-copied.json`, {
          type: "PUT",
        });
        this.copiedAgentId = id;
      } catch {
        this.toasts.error({ data: { message: t("instructions.save_failed") } });
        return;
      }
    }
    this.toasts.success({
      data: { message: t("instructions.copied") },
      duration: "short",
    });
  }

  @action
  viewInstructions() {
    this.modal.show(InstructionsModal, {
      model: { text: this.text, copyInstructions: this.copyInstructions },
    });
  }

  <template>
    <SetupRow
      class="ai-external-agent-instructions"
      ...attributes
      @icon={{if this.instructionsCopied "circle-check" "far-circle"}}
      @state={{if this.instructionsCopied "--done" "--idle"}}
      @title={{if
        this.instructionsCopied
        (t "instructions.copied")
        (t "instructions.title")
      }}
    >
      <:detail>
        {{t "instructions.description"}}
        <DButton
          aria-haspopup="dialog"
          class="btn-link ai-external-agent-instructions__view"
          @action={{this.viewInstructions}}
          @label="discourse_ai.ai_agent.external.instructions.view"
        />
      </:detail>
      <:actions>
        <DButton
          class="ai-external-agent-instructions__copy btn-default"
          @action={{fn this.copyInstructions this.text}}
          @icon="copy"
          @immediate={{true}}
          @label="discourse_ai.ai_agent.external.instructions.copy"
        />
      </:actions>
    </SetupRow>
  </template>
}
