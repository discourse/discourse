import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import Form from "discourse/components/form";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { removeValueFromArray } from "discourse/lib/array-tools";
import getURL from "discourse/lib/get-url";
import { slugify } from "discourse/lib/utilities";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";
import { toPlainObject } from "../lib/utilities.js";
import AiToolCredentials, {
  credentialAliasError,
} from "./ai-tool-credentials.gjs";
import AiToolTest from "./ai-tool-test.gjs";
import AiToolParametersModal from "./modal/ai-tool-parameters-modal.gjs";
import RagOptionsFk from "./rag-options-fk.gjs";
import RagUploader from "./rag-uploader.gjs";

function generatedName(name) {
  const slug = slugify(name ?? "").replaceAll("-", "_");
  const identifier = /^\d/.test(slug) ? `_${slug}` : slug;
  // gemini on vertex ai limits function names to 64 characters
  return identifier.slice(0, 64);
}

function needsManualName(name) {
  return !!name?.trim() && !generatedName(name);
}

function parameterType(parameter) {
  if (parameter.type === "array" && parameter.item_type) {
    return i18n("discourse_ai.tools.array_item_type", {
      type: parameter.item_type,
    });
  }
  return parameter.type;
}

export default class AiToolEditorForm extends Component {
  @service dialog;
  @service modal;
  @service router;
  @service siteSettings;
  @service toasts;

  @tracked isSaving = false;
  @tracked testing = false;
  @tracked testData;
  @tracked testParameters;
  @tracked editingCredentialIndex = null;

  formData = this.#buildFormData();

  #explicitNameGeneration = false;
  #form;

  get #savedToolName() {
    const { name, tool_name: toolName } = this.args.editingModel;
    if (toolName?.trim()) {
      return toolName;
    }
    if (!this.args.isNew && name && !/[^a-zA-Z0-9_]/.test(name)) {
      return name;
    }
    return "";
  }

  @action
  async changeName(data, value, { name, set }) {
    await set(name, value);
    if (data.generate_tool_name) {
      const savedToolName = this.#savedToolName;
      const keepSavedToolName =
        !this.args.isNew &&
        !this.#explicitNameGeneration &&
        savedToolName &&
        generatedName(value) !== savedToolName;

      if (keepSavedToolName && !data.tool_name) {
        await set("tool_name", savedToolName);
      }
      if (keepSavedToolName || needsManualName(value)) {
        await set("generate_tool_name", false);
      }
    }
  }

  @action
  async toggleGeneratedName(data, checked, { name, set }) {
    const generated = generatedName(data.name);
    if (!checked && !data.tool_name) {
      await set("tool_name", generated);
    }
    this.#explicitNameGeneration = checked && !needsManualName(data.name);
    await set(name, this.#explicitNameGeneration);
  }

  @action
  async toggleSharedDescription(data, checked, { name, set }) {
    if (!checked && !data.description) {
      await set("description", data.summary);
    }
    await set(name, checked);
  }

  @action
  editCredential(index) {
    this.editingCredentialIndex = index;
    this.testing = false;
  }

  @action
  showCredentialAliasError(index, error) {
    this.editCredential(index);
    const name = `secret_contracts.${index}.alias`;
    this.#form.removeError(name);
    this.#form.addError(name, {
      title: i18n("discourse_ai.tools.secret_alias"),
      message: i18n(error),
    });
  }

  @action
  manageParameters(form, parameters) {
    this.modal.show(AiToolParametersModal, {
      model: {
        parameters,
        onApply: (updated) => form.set("parameters", updated),
      },
    });
  }

  @action
  registerForm(api) {
    this.#form = api;
  }

  @action
  showSetup() {
    this.testing = false;
  }

  @action
  showTest(data) {
    const tool = this.#saveData(data);
    if (JSON.stringify(tool) !== JSON.stringify(this.testData)) {
      this.testData = tool;
    }
    if (
      JSON.stringify(tool.parameters) !== JSON.stringify(this.testParameters)
    ) {
      this.testParameters = tool.parameters;
    }
    this.testing = true;
  }

  @action
  validateToolName(data, { addError, removeError }) {
    const name = generatedName(data.name);
    const savedToolName = this.#savedToolName;
    if (
      !data.generate_tool_name ||
      !name ||
      (!this.args.isNew && name === savedToolName)
    ) {
      removeError("generate_tool_name");
      return;
    }

    const isReserved = this.args.settings?.reserved_tool_names?.includes(name);
    const isTaken = this.args.tools.content.some(
      (tool) =>
        tool.id !== this.args.model.id &&
        (tool.tool_name?.trim() ? tool.tool_name : tool.name)?.toLowerCase() ===
          name
    );

    if (isReserved || isTaken) {
      addError("generate_tool_name", {
        title: i18n("discourse_ai.tools.generate_tool_name"),
        message: i18n(
          isReserved
            ? "discourse_ai.tools.generated_tool_name_reserved"
            : "discourse_ai.tools.generated_tool_name_taken",
          { name }
        ),
      });
    } else {
      removeError("generate_tool_name");
    }
  }

  @action
  saveFromTest() {
    this.showSetup();
    return this.#form.submit();
  }

  @action
  async save(data) {
    for (const [index, contract] of data.secret_contracts.entries()) {
      const error = credentialAliasError(
        contract.alias,
        data.secret_contracts,
        index
      );
      if (error) {
        this.showCredentialAliasError(index, error);
        return;
      }
    }

    this.isSaving = true;
    try {
      await this.args.model.save(this.#saveData(data));
      for (const [name, value] of Object.entries(data)) {
        if (JSON.stringify(this.#form.get(name)) === JSON.stringify(value)) {
          this.#form.commitField(name);
        }
      }

      this.toasts.success({
        data: { message: i18n("discourse_ai.tools.saved") },
        duration: "short",
      });

      if (
        !this.args.tools.content.some((tool) => tool.id === this.args.model.id)
      ) {
        this.args.tools.content.push(this.args.model);
      }

      if (this.#form.isDirty) {
        return;
      }

      this.editingCredentialIndex = null;
      await this.router.replaceWith(
        "adminPlugins.show.discourse-ai-tools.edit",
        this.args.model
      );
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.isSaving = false;
    }
  }

  @action
  delete() {
    return this.dialog.confirm({
      message: i18n("discourse_ai.tools.confirm_delete"),
      didConfirm: async () => {
        await this.args.model.destroyRecord();
        this.#form.commit();
        removeValueFromArray(this.args.tools.content, this.args.model);
        this.router.transitionTo("adminPlugins.show.discourse-ai-tools.index");
      },
    });
  }

  @action
  exportTool() {
    window.location.href = getURL(
      `/admin/plugins/discourse-ai/ai-tools/${this.args.model.id}/export.json`
    );
  }

  @action
  removeUpload(form, currentUploads, upload) {
    form.set(
      "rag_uploads",
      currentUploads.filter((file) => file.id !== upload.id)
    );
  }

  #buildFormData() {
    const tool = this.args.editingModel;
    const parameters = toPlainObject(tool.parameters ?? []).map(
      (parameter) => ({
        ...parameter,
        isEnum: !!parameter.enum?.length,
      })
    );
    const secretBindings = new Map(
      (tool.secret_bindings ?? []).map((binding) => [
        binding.alias,
        binding.ai_secret_id,
      ])
    );
    const secretContracts = (tool.secret_contracts ?? []).map((contract) => ({
      alias: contract.alias,
      ai_secret_id:
        secretBindings.get(contract.alias) ?? contract.ai_secret_id ?? null,
    }));
    const name = tool.name ?? "";
    const toolName = this.#savedToolName;
    const description = tool.description ?? "";
    const summary = tool.summary ?? description;
    const generated = generatedName(name);

    return {
      id: tool.id,
      name,
      tool_name: toolName === generated ? "" : toolName,
      generate_tool_name:
        !needsManualName(name) && (!toolName || toolName === generated),
      description: summary === description ? "" : description,
      summary,
      use_shared_description: summary === description,
      parameters,
      secret_contracts: secretContracts,
      script: tool.script ?? "",
      rag_uploads: toPlainObject(tool.rag_uploads ?? []),
      rag_chunk_tokens: tool.rag_chunk_tokens,
      rag_chunk_overlap_tokens: tool.rag_chunk_overlap_tokens,
      rag_llm_model_id: tool.rag_llm_model_id,
    };
  }

  #saveData(data) {
    const {
      generate_tool_name: generateToolName,
      use_shared_description: useSharedDescription,
      ...tool
    } = toPlainObject(data);

    if (generateToolName) {
      tool.tool_name = generatedName(tool.name);
    }
    if (useSharedDescription) {
      tool.description = tool.summary;
    }

    tool.parameters.forEach((parameter) => {
      if (!parameter.isEnum) {
        delete parameter.enum;
      }
      delete parameter.isEnum;
      if (parameter.type !== "array" || !parameter.item_type) {
        delete parameter.item_type;
      }
    });

    tool.secret_bindings = tool.secret_contracts.map(
      ({ alias, ai_secret_id }) => ({
        alias,
        ai_secret_id,
      })
    );
    tool.secret_contracts = tool.secret_contracts.map(({ alias }) => ({
      alias,
    }));

    return tool;
  }

  <template>
    <Form
      class="ai-tool-editor"
      @commitOnSubmit={{false}}
      @data={{this.formData}}
      @onRegisterApi={{this.registerForm}}
      @onSubmit={{this.save}}
      @validate={{this.validateToolName}}
      as |form data|
    >
      <nav
        aria-label={{i18n "discourse_ai.tools.editor_navigation"}}
        class="ai-tool-editor__nav"
      >
        <DButton
          aria-pressed={{if this.testing "false" "true"}}
          class="btn-flat"
          @action={{this.showSetup}}
          @label="discourse_ai.tools.setup"
        />
        <DButton
          aria-pressed={{if this.testing "true" "false"}}
          class="btn-flat"
          @action={{fn this.showTest data}}
          @label="discourse_ai.tools.test_script"
        />
      </nav>

      <div class="ai-tool-editor__setup" hidden={{this.testing}}>
        <form.Field
          @description={{i18n "discourse_ai.tools.name_help"}}
          @format="large"
          @name="name"
          @onSet={{fn this.changeName data}}
          @title={{i18n "discourse_ai.tools.name"}}
          @type="input"
          @validation="required|length:1,100"
          as |field|
        >
          <field.Control />
        </form.Field>

        <form.Field
          @description={{i18n "discourse_ai.tools.summary_help"}}
          @format="full"
          @name="summary"
          @title={{i18n "discourse_ai.tools.description"}}
          @type="textarea"
          @validation="required|length:1,255"
          as |field|
        >
          <field.Control @height={{60}} />
        </form.Field>

        <div class="ai-tool-editor__agent-options">
          <div class="ai-tool-editor__agent-option">
            <form.Field
              @disabled={{needsManualName data.name}}
              @helpText={{if
                (and data.generate_tool_name (generatedName data.name))
                (i18n
                  "discourse_ai.tools.generated_tool_name"
                  name=(generatedName data.name)
                )
              }}
              @name="generate_tool_name"
              @onSet={{fn this.toggleGeneratedName data}}
              @title={{i18n "discourse_ai.tools.generate_tool_name"}}
              @type="checkbox"
              as |field|
            >
              <field.Control />
            </form.Field>

            {{#unless data.generate_tool_name}}
              <form.Field
                class="ai-tool-editor__agent-value"
                @description={{i18n "discourse_ai.tools.tool_name_help"}}
                @format="large"
                @name="tool_name"
                @title={{i18n "discourse_ai.tools.tool_name"}}
                @type="input"
                @validation="required|length:1,100"
                as |field|
              >
                <field.Control />
              </form.Field>
            {{/unless}}
          </div>

          <div class="ai-tool-editor__agent-option">
            <form.Field
              @helpText={{if
                data.use_shared_description
                (i18n "discourse_ai.tools.description_discovery_help")
              }}
              @name="use_shared_description"
              @onSet={{fn this.toggleSharedDescription data}}
              @title={{i18n "discourse_ai.tools.use_shared_description"}}
              @type="checkbox"
              as |field|
            >
              <field.Control />
            </form.Field>

            {{#unless data.use_shared_description}}
              <form.Field
                class="ai-tool-editor__agent-value"
                @description={{i18n
                  "discourse_ai.tools.description_discovery_help"
                }}
                @format="full"
                @name="description"
                @title={{i18n "discourse_ai.tools.agent_description"}}
                @type="textarea"
                @validation="required|length:1,1000"
                as |field|
              >
                <field.Control @height={{60}} />
              </form.Field>
            {{/unless}}
          </div>
        </div>

        <AiToolCredentials
          @contracts={{data.secret_contracts}}
          @editingIndex={{this.editingCredentialIndex}}
          @form={{form}}
          @onAliasError={{this.showCredentialAliasError}}
          @onEdit={{this.editCredential}}
          @secrets={{@secrets}}
        />

        {{#if this.siteSettings.ai_embeddings_enabled}}
          <section class="ai-tool-editor__box ai-tool-editor__resources">
            <RagUploader
              @allowImages={{@settings.rag_images_enabled}}
              @heading={{i18n "discourse_ai.tools.reference_files"}}
              @onRemove={{fn this.removeUpload form data.rag_uploads}}
              @target={{data}}
              @targetName="AiTool"
              @updateUploads={{fn form.set "rag_uploads"}}
            />
            <RagOptionsFk
              @allowImages={{@settings.rag_images_enabled}}
              @data={{data}}
              @form={{form}}
              @llms={{@llms}}
            />
          </section>
        {{/if}}

        <form.Section @title={{i18n "discourse_ai.tools.script"}}>
          <div class="ai-tool-editor__box ai-tool-editor__parameters">
            <div class="ai-tool-editor__box-heading">
              <strong>
                {{#if data.parameters.length}}
                  {{i18n
                    "discourse_ai.tools.parameter_count"
                    count=data.parameters.length
                  }}
                {{else}}
                  {{i18n "discourse_ai.tools.no_parameters"}}
                {{/if}}
              </strong>
              <DButton
                class="btn-primary"
                @action={{fn this.manageParameters form data.parameters}}
                @label={{if
                  data.parameters.length
                  "discourse_ai.tools.manage_parameters"
                  "discourse_ai.tools.add_parameter"
                }}
              />
            </div>
            {{#if data.parameters.length}}
              <ul class="ai-tool-editor__parameter-list">
                {{#each data.parameters as |parameter|}}
                  <li>
                    <span>{{parameterType parameter}}</span>
                    <code>{{parameter.name}}</code>
                    {{#if parameter.required}}
                      <span>{{i18n
                          "discourse_ai.tools.parameter_required"
                        }}</span>
                    {{/if}}
                    <p>{{parameter.description}}</p>
                  </li>
                {{/each}}
              </ul>
            {{/if}}
          </div>
          <form.Field
            @format="full"
            @name="script"
            @title={{i18n "discourse_ai.tools.javascript"}}
            @type="code"
            @validation="required|length:1,100000"
            as |field|
          >
            <field.Control @height={{260}} @lang="javascript" />
          </form.Field>
        </form.Section>

        <form.Actions>
          <form.Submit
            class="ai-tool-editor__save"
            @label="discourse_ai.tools.save"
          />
          {{#unless @isNew}}
            <form.Button
              @action={{this.exportTool}}
              @label="discourse_ai.tools.export"
            />
            <form.Button
              class="btn-danger"
              @action={{this.delete}}
              @icon="trash-can"
              @label="discourse_ai.tools.delete"
            />
          {{/unless}}
        </form.Actions>
      </div>
    </Form>

    {{#if this.testData}}
      {{#each (array this.testParameters) as |parameters|}}
        <AiToolTest
          hidden={{not this.testing}}
          @isSaving={{this.isSaving}}
          @onCredential={{this.editCredential}}
          @onSave={{this.saveFromTest}}
          @parameters={{parameters}}
          @showReferenceFilesNote={{or
            this.formData.rag_uploads.length
            this.testData.rag_uploads.length
          }}
          @toolData={{this.testData}}
          @toolId={{@editingModel.id}}
        />
      {{/each}}
    {{/if}}
  </template>
}
