import type { CompletionSection } from "@codemirror/autocomplete";

/** How a Liquid variable or property completion is shown. */
export interface LiquidCompletionMetadata {
  /** Shown beside the name. */
  detail?: string;
  /** Plain text shown while the completion is selected. */
  info?: string;
  /** Raises or lowers the completion's ranking. */
  boost?: number;
  /** Heading the completion is listed under. */
  section?: CompletionSection;
}

/** What the built-in Liquid language knows about the renderer. */
export interface LiquidOptions {
  /** Language of the content around the tags. Defaults to HTML. */
  base?: "html" | "text";
  /**
   * Sample of the values a template renders with, or a function returning one,
   * called on each completion. An array's elements give the shape of its items.
   */
  scope?: object | (() => object);
  /**
   * Opening tags the renderer accepts. Defaults to standard Liquid. Include `#`
   * when it accepts inline comments.
   */
  tags?: readonly string[];
  /** Filters the renderer accepts. Defaults to standard Liquid. */
  filters?: readonly string[];
  /**
   * Annotates a completion; null hides it. `path` is where the name lives in
   * `scope`, with a loop variable or assigned name read as its source and `[]`
   * for an array element. `value` is the sample found there, if any.
   */
  describe?: (
    path: readonly string[],
    value: unknown,
    context: {
      /** True for a standalone name, false for a property of another value. */
      variable: boolean;
    }
  ) => LiquidCompletionMetadata | null | undefined;
}
