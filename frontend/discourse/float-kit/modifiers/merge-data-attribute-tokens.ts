import { registerDestructor } from "@ember/destroyable";
import type Owner from "@ember/owner";
import type { ModifierLike } from "@glint/template";
import Modifier, { type ArgsFor } from "ember-modifier";

export interface MergeTokensSignature {
  Element: Element;
  Args: {
    /** Structural tokens to merge with the attribute provided by the caller. */
    Positional: (string | string[] | false | null | undefined)[];
    Named: {
      /** Receives only the caller's tokens, for example on a scroll container. */
      mirrorTo?: Element | ((element: Element) => Element | null) | null;
      /** Tokens the mirror keeps when the source is removed. */
      mirrorTargetTokens?: string;
    };
  };
}

function tokenize(value: string | null) {
  return value?.split(/\s+/).filter(Boolean) ?? [];
}

/** Keeps structural tokens in sync when the template replaces a data attribute. */
export default function mergeDataAttributeTokens(
  attributeName: string
): ModifierLike<MergeTokensSignature> {
  function read(element: Element) {
    return tokenize(element.getAttribute(attributeName));
  }

  function write(element: Element, tokens: string[]) {
    const value = [...new Set(tokens)].join(" ");
    if (value === (element.getAttribute(attributeName) ?? "")) {
      return;
    }
    if (value) {
      element.setAttribute(attributeName, value);
    } else {
      element.removeAttribute(attributeName);
    }
  }

  return class MergeDataAttributeTokens extends Modifier<MergeTokensSignature> {
    #consumer: string[] = [];
    #structural: string[] = [];
    #mirror: Element | null = null;
    #mirrorTokens: string[] = [];
    #observer?: MutationObserver;

    constructor(owner: Owner, args: ArgsFor<MergeTokensSignature>) {
      super(owner, args);
      registerDestructor(this, () => this.#disconnect());
    }

    modify(
      element: Element,
      positional: MergeTokensSignature["Args"]["Positional"],
      {
        mirrorTargetTokens = "",
        mirrorTo = null,
      }: MergeTokensSignature["Args"]["Named"]
    ) {
      const target =
        typeof mirrorTo === "function" ? mirrorTo(element) : mirrorTo;
      const changed = this.#observer
        ?.takeRecords()
        .some((record) => record.target === element);
      this.#consumer = this.#consumerTokens(
        read(element),
        Boolean(target && changed)
      );
      this.#structural = tokenize(positional.flat().filter(Boolean).join(" "));

      if (!this.#observer || target !== this.#mirror) {
        this.#disconnect();
        this.#mirror = target;
        this.#observe(element, target);
      }

      this.#mirrorTokens = tokenize(mirrorTargetTokens);
      write(element, [...this.#consumer, ...this.#structural]);
      this.#syncMirror();
    }

    #consumerTokens(tokens: string[], mirrorSourceChanged: boolean) {
      // Sibling modifiers append tokens in place. A template replacement can
      // remove our structure and claim tokens that previously belonged to us.
      if (
        mirrorSourceChanged ||
        this.#structural.some((token) => !tokens.includes(token))
      ) {
        return tokens;
      }
      return tokens.filter(
        (token) =>
          !this.#structural.includes(token) || this.#consumer.includes(token)
      );
    }

    #observe(element: Element, target: Element | null) {
      this.#observer = new MutationObserver((records) => {
        if (records.some((record) => record.target === element)) {
          const tokens = read(element);
          this.#consumer = this.#consumerTokens(tokens, Boolean(this.#mirror));
          // Another modifier can share this attribute. Only append missing tokens.
          write(element, [...tokens, ...this.#structural]);
        }
        this.#syncMirror();
      });
      const options = { attributeFilter: [attributeName] };
      this.#observer.observe(element, options);
      if (target) {
        this.#observer.observe(target, options);
      }
    }

    #syncMirror() {
      if (this.#mirror) {
        write(this.#mirror, [...this.#mirrorTokens, ...this.#consumer]);
      }
      // Ignore our own writes when the next consumer update arrives.
      this.#observer?.takeRecords();
    }

    #disconnect() {
      this.#observer?.disconnect();
      if (this.#mirror) {
        write(this.#mirror, this.#mirrorTokens);
      }
    }
  };
}
