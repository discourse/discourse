import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { findAll } from "@ember/test-helpers";
import DSelect from "discourse/ui-kit/select/d-select";

export const ITEMS = [
  { id: 1, name: "Apple" },
  { id: 2, name: "Banana" },
  { id: 3, name: "Cherry pie" },
];

// A controlled host: it owns @value and updates it from @onChange, exactly as a
// consumer (or FormKit) does.
export class Host extends Component {
  @tracked value = this.args.value ?? null;

  @action
  onChange(value) {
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
        {{~option.record.name~}}
      </:selection>
      <:option as |option|>
        {{~option.record.name~}}
      </:option>
    </DSelect>
  </template>
}

export class DefaultHost extends Component {
  @tracked value = this.args.value ?? (this.args.multiple ? [] : null);

  get options() {
    return this.args.options ?? ITEMS;
  }

  @action
  onChange(value) {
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

export class MultiLimitsHost extends Component {
  @tracked value = this.args.value ?? [];

  get options() {
    return this.args.options ?? ITEMS;
  }

  @action
  onChange(value, payload) {
    this.args.onChange?.(value, payload);
    this.value = value;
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
        {{~option.record.name~}}
      </:selection>
      <:option as |option|>
        {{~option.record.name~}}
      </:option>
    </DSelect>
  </template>
}

/**
 * Makes the page behave like Firefox and Safari, which fire no `focusout` for a focused element
 * that is removed, by swallowing `focusout` from options until the returned function runs.
 */
export function withoutOptionFocusout() {
  const swallow = (event) =>
    event.target.matches?.("[role='option']") &&
    event.stopImmediatePropagation();
  window.addEventListener("focusout", swallow, true);
  return () => window.removeEventListener("focusout", swallow, true);
}

export function optionWithText(text) {
  return findAll("[role='option']").find((option) =>
    option.textContent.includes(text)
  );
}

let probedSelectEngine;

/**
 * A `DSelect` that records its engine, for tests that drive engine internals (`revealMore`,
 * `reload`) which no consumer-facing surface exposes.
 */
export class EngineProbe extends DSelect {
  constructor() {
    super(...arguments);
    probedSelectEngine = this.engine;
  }
}

/** The engine of the most recently constructed {@link EngineProbe}. */
export function probedEngine() {
  return probedSelectEngine;
}
