import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import type Owner from "@ember/owner";
import { findAll } from "@ember/test-helpers";
import DSelect, {
  type DSelectSignature,
} from "discourse/ui-kit/select/d-select";
import type {
  default as SelectEngine,
  SelectRecord,
  SelectValue,
} from "discourse/ui-kit/select/select-engine";

type SelectArgs = DSelectSignature["Args"];

/** What a select's `@onChange` receives. */
type ChangeArgs = Parameters<NonNullable<SelectArgs["onChange"]>>;

/** The fixture records' name, which the engine types as unknown. */
function recordName(option: { record: SelectRecord }): string {
  return option.record.name as string;
}

export const ITEMS = [
  { id: 1, name: "Apple" },
  { id: 2, name: "Banana" },
  { id: 3, name: "Cherry pie" },
];

interface HostSignature {
  Args: {
    /** The starting value. */
    value?: SelectValue;
    variant?: SelectArgs["variant"];
  };
}

// A controlled host: it owns @value and updates it from @onChange, exactly as a
// consumer (or FormKit) does.
export class Host extends Component<HostSignature> {
  @tracked value: SelectValue = this.args.value ?? null;

  @action
  onChange(value: ChangeArgs[0]) {
    this.value = value;
  }

  <template>
    <DSelect
      @identifier="test-select"
      @kind="test-select"
      @onChange={{this.onChange}}
      @options={{ITEMS}}
      @texts={{hash placeholder="Pick one"}}
      @value={{this.value}}
      @variant={{@variant}}
    >
      <:selection as |option|>
        {{~recordName option~}}
      </:selection>
      <:option as |option|>
        {{~recordName option~}}
      </:option>
    </DSelect>
  </template>
}

interface DefaultHostSignature {
  Args: {
    labelField?: SelectArgs["labelField"];
    multiple?: SelectArgs["multiple"];
    /** Defaults to {@link ITEMS}. */
    options?: SelectArgs["options"];
    /** The starting value. */
    value?: SelectValue;
    variant?: SelectArgs["variant"];
  };
}

export class DefaultHost extends Component<DefaultHostSignature> {
  @tracked
  value: SelectValue = this.args.value ?? (this.args.multiple ? [] : null);

  get options() {
    return this.args.options ?? ITEMS;
  }

  @action
  onChange(value: ChangeArgs[0]) {
    this.value = value;
  }

  <template>
    <DSelect
      @labelField={{@labelField}}
      @multiple={{@multiple}}
      @onChange={{this.onChange}}
      @options={{this.options}}
      @texts={{hash placeholder="Pick one"}}
      @value={{this.value}}
      @variant={{@variant}}
    />
  </template>
}

interface MultiLimitsHostSignature {
  Args: {
    allowCreate?: SelectArgs["allowCreate"];
    clearMode?: SelectArgs["clearMode"];
    createOption?: SelectArgs["createOption"];
    maximum?: SelectArgs["maximum"];
    minimum?: SelectArgs["minimum"];
    /** Called with each change before the host applies it. */
    onChange?: (...args: ChangeArgs) => void;
    /** Defaults to {@link ITEMS}. */
    options?: SelectArgs["options"];
    /** The starting value. */
    value?: SelectValue;
  };
}

export class MultiLimitsHost extends Component<MultiLimitsHostSignature> {
  @tracked value: SelectValue = this.args.value ?? [];

  get options() {
    return this.args.options ?? ITEMS;
  }

  @action
  onChange(...args: ChangeArgs) {
    this.args.onChange?.(...args);
    this.value = args[0];
  }

  <template>
    <DSelect
      @allowCreate={{@allowCreate}}
      @clearMode={{@clearMode}}
      @createOption={{@createOption}}
      @identifier="test-multi-limits"
      @kind="test-multi-limits"
      @maximum={{@maximum}}
      @minimum={{@minimum}}
      @multiple={{true}}
      @onChange={{this.onChange}}
      @options={{this.options}}
      @texts={{hash placeholder="Pick some"}}
      @value={{this.value}}
    >
      <:selection as |option|>
        {{~recordName option~}}
      </:selection>
      <:option as |option|>
        {{~recordName option~}}
      </:option>
    </DSelect>
  </template>
}

/**
 * Makes the page behave like Firefox and Safari, which fire no `focusout` for a focused element
 * that is removed, by swallowing `focusout` from options until the returned function runs.
 */
export function withoutOptionFocusout(): () => void {
  const swallow = (event: FocusEvent) =>
    (event.target as Element | null)?.matches?.("[role='option']") &&
    event.stopImmediatePropagation();
  window.addEventListener("focusout", swallow, true);
  return () => window.removeEventListener("focusout", swallow, true);
}

export function optionWithText(text: string): Element | undefined {
  return findAll("[role='option']").find((option) =>
    option.textContent?.includes(text)
  );
}

let probedSelectEngine: SelectEngine | undefined;

/**
 * A `DSelect` that records its engine, for tests that drive engine internals (`revealMore`,
 * `reload`) which no consumer-facing surface exposes.
 */
export class EngineProbe extends DSelect {
  constructor(owner: Owner, args: SelectArgs) {
    super(owner, args);
    probedSelectEngine = this.engine;
  }
}

/** The engine of the most recently constructed {@link EngineProbe}. */
export function probedEngine(): SelectEngine | undefined {
  return probedSelectEngine;
}
