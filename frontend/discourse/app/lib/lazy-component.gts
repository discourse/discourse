import Component from "@glimmer/component";
import type { ComponentLike } from "@glint/template";
import curryComponent from "ember-curry-component";
import DAsyncContent from "discourse/ui-kit/d-async-content";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

interface LazyComponentOptions {
  /**
   * Rendered while the code loads. When omitted, a loading spinner is shown if
   * loading takes more than a moment.
   * Pass `null` to render nothing.
   */
  loading?: ComponentLike | null;
}

// The wrapper forwards whatever it receives, so inside it the loaded component takes any
// arguments and attributes, and outside it the wrapper takes the loaded component's signature.
interface ForwardingSignature {
  Args: Record<string, unknown>;
  Element: Element;
}

type Forwarding = ComponentLike<ForwardingSignature>;

interface Lazy {
  load: () => Forwarding | Promise<Forwarding>;
  loading: ComponentLike | null;
}

const LoadingSpinner: ComponentLike = <template>
  <DConditionalLoadingSpinner @condition={{true}} @delayed={{true}} />
</template>;

class LazyComponent extends Component<ForwardingSignature> {
  declare static lazy: Lazy;

  lazy = (this.constructor as typeof LazyComponent).lazy;

  <template>
    <DAsyncContent @asyncData={{this.lazy.load}}>
      <:loading>
        {{#if this.lazy.loading}}
          {{#let this.lazy.loading as |Loading|}}
            <Loading />
          {{/let}}
        {{/if}}
      </:loading>
      <:content as |LoadedComponent|>
        {{#let (curryComponent LoadedComponent this.args) as |Loaded|}}
          <Loaded ...attributes />
        {{/let}}
      </:content>
    </DAsyncContent>
  </template>
}

/**
 * Wraps a component so that its code loads the first time it renders. Use it
 * to keep a large component that is rarely shown out of the code that loads
 * up front.
 *
 * The wrapper passes its arguments and attributes through to the loaded
 * component. It does not pass blocks through. Once the code has loaded, later
 * renders show the component straight away.
 *
 * ```gjs
 * const ComplexChart = lazyComponent(() => import("./complex-chart"));
 *
 * <template><ComplexChart @data={{@data}} /></template>
 * ```
 *
 * @param loader - calls `import()` with a literal path, so the build can find it
 * @param options - how to render while the code loads
 * @returns a component that renders the loaded component
 */
export default function lazyComponent<S>(
  loader: () => Promise<{ default: ComponentLike<S> }>,
  { loading = LoadingSpinner }: LazyComponentOptions = {}
): ComponentLike<S> {
  let loaded: Forwarding | undefined;
  let promise: Promise<Forwarding> | undefined;

  const lazy: Lazy = {
    load: () =>
      loaded ??
      (promise ??= loader().then(
        (module) => (loaded = module.default as unknown as Forwarding)
      )),
    loading,
  };

  return class extends LazyComponent {
    static lazy = lazy;
  } as unknown as ComponentLike<S>;
}
