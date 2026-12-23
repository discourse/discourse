import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { uniqueId } from "@ember/helper";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { cancel } from "@ember/runloop";
import { service } from "@ember/service";
import discourseLater from "discourse/lib/later";
import { i18n } from "discourse-i18n";
import {
  schemaFieldsForNodeInput,
  schemaFieldsForNodeOutput,
} from "../../../lib/workflows/data-preview.js";
import { buildScope } from "../../../lib/workflows/expression-context.js";
import buildExpressionExtensions from "../../../lib/workflows/expression-extensions/index.js";
import {
  inputIndexForConnection,
  nodeOutputJsonPath,
  outputIndexForConnection,
} from "../../../lib/workflows/expression-paths.js";
import { schemaFieldsForItems } from "../../../lib/workflows/schema-fields.js";
import {
  ancestorOutputNodes,
  inputConnectionsForNode,
  previousNodeForConnection,
} from "../../../lib/workflows/schema-graph.js";
import ExpressionPreview from "../variable/expression-preview.gjs";
import VariableInput from "../variable/input.gjs";
import ReferencePropertyPicker from "../variable/reference-property-picker.gjs";

const REFERENCE_PICKER_IDENTIFIER = "workflows-reference-picker";

export default class ExpressionInput extends Component {
  @service siteSettings;
  @service workflowsNodeTypes;
  @service menu;

  @tracked isFocused = false;
  @tracked segments = [];
  hintId = uniqueId();
  wrapperElement = null;
  #editorView = null;
  #focusOutTimer = null;
  #liveScope = new Proxy(Object.create(null), {
    get: (_, key) => this.#currentScope()[key],
    has: (_, key) => key in this.#currentScope(),
  });
  #pickerDismiss = null;
  #pickerEditorElement = null;
  #pickerTrigger = null;
  #scope = null;
  #scopeOutputSchemas = null;

  willDestroy() {
    super.willDestroy(...arguments);
    cancel(this.#focusOutTimer);
    this.#closeReferencePicker();
  }

  get displayValue() {
    const val = this.args.field.value;
    if (typeof val === "string" && val.startsWith("=")) {
      return val.slice(1);
    }
    return val ?? "";
  }

  get triggerElement() {
    return (
      this.wrapperElement?.querySelector(".workflows-variable-input") ||
      this.wrapperElement
    );
  }

  @action
  buildExtensions(cmParams) {
    const { graph, itemPrefix, node, session, ancestorNodes } =
      this.#scopeOptions();

    return buildExpressionExtensions(cmParams, {
      scope: this.#liveScope,
      ancestorNodes,
      nodes: graph.nodes,
      itemPrefix,
      workflowId: session?.workflowId,
      nodeId: node?.id,
      onSegmentsResolved: (segs) => (this.segments = segs),
      onOpenReferencePicker: this.openReferencePicker,
    });
  }

  @action
  refreshScope() {
    this.#editorView?.dispatch({ selection: this.#editorView.state.selection });
  }

  @action
  openReferencePicker({ trigger, properties, current, onSelect, onEdit }) {
    // Re-triggering on the same pill toggles the dropdown shut rather than
    // closing and reopening it.
    if (this.#pickerTrigger === trigger) {
      this.#closeReferencePicker();
      return;
    }

    this.#pickerTrigger = trigger;
    this.menu.show(trigger, {
      identifier: REFERENCE_PICKER_IDENTIFIER,
      component: ReferencePropertyPicker,
      placement: "bottom-start",
      // TODO (select-kit-replacement-cleanup): Always autofocus after rollout.
      // The legacy picker focuses its own filter, and has nothing to focus without properties.
      autofocus: this.siteSettings.enable_new_select_controls,
      // The pill can't take focus, so closing returns to the editor, which keeps it selected.
      focusTarget: () => this.#editorView?.contentDOM ?? null,
      data: {
        properties,
        current,
        onSelect: onSelect
          ? (name) => {
              this.#closeReferencePicker();
              onSelect(name);
            }
          : null,
        onEdit: onEdit
          ? () => {
              this.#closeReferencePicker();
              onEdit();
            }
          : null,
        // Fires however the menu closes (incl. float-kit's own outside-click),
        // so our open-state can't go stale. Scoped to this trigger so a menu
        // being replaced by another pill's doesn't clear the new one.
        onClose: () => {
          if (this.#pickerTrigger === trigger) {
            this.#pickerTrigger = null;
            this.#teardownPickerDismiss();
          }
        },
      },
    });
    this.#armPickerDismiss();
  }

  @action
  handleChange(value) {
    this.args.field.set(`=${value}`);
  }

  @action
  handleFocusIn() {
    cancel(this.#focusOutTimer);
    this.isFocused = true;
  }

  @action
  handleFocusOut() {
    this.#focusOutTimer = discourseLater(() => {
      if (this.isDestroying) {
        return;
      }
      const editor = this.wrapperElement?.querySelector(".cm-editor");
      if (editor?.contains(document.activeElement)) {
        return;
      }
      const tooltip = document.querySelector(
        '[data-identifier="expression-preview"]'
      );
      if (tooltip?.contains(document.activeElement)) {
        return;
      }
      this.isFocused = false;
    }, 150);
  }

  @action
  labelEditor(view) {
    this.#editorView = view;
    if (this.args.inputId) {
      view.contentDOM.id = this.args.inputId;
    }
    if (this.args.inputLabel) {
      view.contentDOM.setAttribute("aria-label", this.args.inputLabel);
    } else if (this.args.field?.showTitle && this.args.field.labelId) {
      view.contentDOM.setAttribute("aria-labelledby", this.args.field.labelId);
    }
    view.contentDOM.setAttribute("aria-describedby", this.hintId);
  }

  @action
  registerWrapper(element) {
    this.wrapperElement = element;
  }

  #currentScope() {
    const outputSchemas = this.args.session?.outputSchemas;
    if (!this.#scope || this.#scopeOutputSchemas !== outputSchemas) {
      this.#scopeOutputSchemas = outputSchemas;
      this.#scope = buildScope(this.#scopeOptions());
    }

    return this.#scope;
  }

  #scopeOptions() {
    const session = this.args.session;
    const node = session?.editingNode;
    const graph = {
      nodes: session?.graphNodes || [],
      connections: session?.graphConnections || [],
    };
    const itemPrefix =
      this.workflowsNodeTypes.expressionContext.item_prefix || "$json";
    const runData = session?.lastExecutionRunData || {};
    const declaredOutputSchemas = session?.outputSchemas;
    const previousConnection = node
      ? inputConnectionsForNode(node, graph)[0]
      : null;
    const previousNode = previousNodeForConnection(previousConnection, graph);
    const currentInputIndex = previousConnection
      ? inputIndexForConnection(previousConnection)
      : 0;
    const previousOutputIndex = previousConnection
      ? outputIndexForConnection(previousConnection)
      : 0;
    const pinnedInputItems =
      previousOutputIndex === 0
        ? session?.pinnedItemsForNode(previousNode?.name)
        : undefined;
    const inputFields = node
      ? schemaFieldsForNodeInput(runData, node.name, {
          inputIndex: currentInputIndex,
          node,
          sourceNode: previousNode,
          outputIndex: previousOutputIndex,
          prefix: itemPrefix,
          pinnedItems: pinnedInputItems,
          declaredOutputSchemas,
        })
      : [];
    // Pinned sample data, falling back to the last run.
    const ancestorNodes = node
      ? ancestorOutputNodes(node, graph).map((ancestor) => {
          const pinnedItems =
            ancestor.outputIndex === 0
              ? session?.pinnedItemsForNode(ancestor.node.name)
              : undefined;
          const prefix = nodeOutputJsonPath(runData, ancestor.node.name, {
            outputIndex: ancestor.outputIndex,
            node: ancestor.node,
            itemCount: pinnedItems?.length,
          });
          return {
            node: ancestor.node,
            fields:
              pinnedItems === undefined
                ? schemaFieldsForNodeOutput(runData, ancestor.node.name, {
                    outputIndex: ancestor.outputIndex,
                    node: ancestor.node,
                    prefix,
                    declaredOutputSchemas,
                  })
                : schemaFieldsForItems(pinnedItems, { prefix }),
          };
        })
      : [];

    return {
      graph,
      itemPrefix,
      node,
      session,
      inputFields,
      ancestorNodes,
      siteSettings: this.siteSettings,
      globalVars: this.workflowsNodeTypes.workflowVars,
      workflowVariables: session?.variables,
      nodes: graph.nodes,
    };
  }

  // CodeMirror swallows pointerdowns before float-kit's outside-click detector
  // sees them, so dismiss on a capture listener instead.
  #armPickerDismiss() {
    this.#teardownPickerDismiss();
    const editor = this.wrapperElement?.querySelector(".cm-editor");
    if (!editor) {
      return;
    }
    this.#pickerEditorElement = editor;
    this.#pickerDismiss = (event) => {
      // A pointerdown on the pill that owns the open dropdown is left to the
      // pill's own click handler, which toggles it shut — closing here too
      // would make it close and immediately reopen.
      const openPill = this.#pickerTrigger?.closest?.(".cm-wf-reference-pill");
      if (
        openPill &&
        event.target?.closest?.(".cm-wf-reference-pill") === openPill
      ) {
        return;
      }
      this.#closeReferencePicker();
    };
    editor.addEventListener("pointerdown", this.#pickerDismiss, {
      capture: true,
    });
  }

  #teardownPickerDismiss() {
    if (this.#pickerEditorElement && this.#pickerDismiss) {
      this.#pickerEditorElement.removeEventListener(
        "pointerdown",
        this.#pickerDismiss,
        { capture: true }
      );
    }
    this.#pickerEditorElement = null;
    this.#pickerDismiss = null;
  }

  #closeReferencePicker() {
    this.#pickerTrigger = null;
    this.menu.close(REFERENCE_PICKER_IDENTIFIER);
    this.#teardownPickerDismiss();
  }

  <template>
    <div
      {{didInsert this.registerWrapper}}
      {{didUpdate this.refreshScope @session.outputSchemas}}
    >
      <VariableInput
        @extensions={{this.buildExtensions}}
        @onChange={{this.handleChange}}
        @onFocusIn={{this.handleFocusIn}}
        @onFocusOut={{this.handleFocusOut}}
        @onSetup={{this.labelEditor}}
        @value={{this.displayValue}}
      />
    </div>
    <span hidden id={{this.hintId}}>
      {{i18n "discourse_workflows.reference_pill.editor_hint"}}
    </span>
    <ExpressionPreview
      @segments={{this.segments}}
      @trigger={{this.triggerElement}}
      @visible={{this.isFocused}}
    />
  </template>
}
