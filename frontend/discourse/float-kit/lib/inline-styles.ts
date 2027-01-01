/** Temporary inline overrides that preserve later changes by the element's owner. */
export default class InlineStyles {
  #properties = new Map<
    string,
    {
      originalValue: string;
      originalPriority: string;
      writtenValue?: string;
      writtenPriority?: string;
    }
  >();
  #style: CSSStyleDeclaration;

  constructor(style: CSSStyleDeclaration) {
    this.#style = style;
  }

  /** Read the value that would remain after removing the override. */
  originalValue(property: string) {
    return (
      this.#ownedStyle(property)?.originalValue ??
      this.#style.getPropertyValue(property)
    );
  }

  /** Repeated writes keep the consumer's last value and priority for restoration. */
  set(property: string, value: string | number | null, priority?: "important") {
    let state = this.#ownedStyle(property);
    if (!state) {
      state = {
        originalValue: this.#style.getPropertyValue(property),
        originalPriority: this.#style.getPropertyPriority(property),
      };
      this.#properties.set(property, state);
    }

    this.#write(property, value, priority);
    state.writtenValue = this.#style.getPropertyValue(property);
    state.writtenPriority = this.#style.getPropertyPriority(property);
  }

  /** Leave a property untouched if the consumer has since changed it. */
  restore(property: string) {
    const state = this.#ownedStyle(property);
    this.#properties.delete(property);
    if (state) {
      this.#write(property, state.originalValue, state.originalPriority);
    }
  }

  /** Retain overrides in `except` for a later restore. */
  restoreAll(except?: ReadonlySet<string>) {
    for (const property of this.#properties.keys()) {
      if (!except?.has(property)) {
        this.restore(property);
      }
    }
  }

  #write(property: string, value: string | number | null, priority?: string) {
    // WebKit ignores a lower-priority write to an important custom property.
    if (
      !priority &&
      property.startsWith("--") &&
      this.#style.getPropertyPriority(property)
    ) {
      this.#style.removeProperty(property);
    }
    this.#style.setProperty(
      property,
      typeof value === "number" ? String(value) : value,
      priority
    );
  }

  #ownedStyle(property: string) {
    const state = this.#properties.get(property);
    if (
      state &&
      state.writtenValue === this.#style.getPropertyValue(property) &&
      state.writtenPriority === this.#style.getPropertyPriority(property)
    ) {
      return state;
    }
  }
}
