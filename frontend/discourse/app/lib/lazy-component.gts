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

const LoadingSpinner: ComponentLike = <template>
  <DConditionalLoadingSpinner @condition={{true}} @delayed={{true}} />
</template>;

/**
 * Wraps a component so that its code loads the first time it renders. Use it
 * to keep a large component that is rarely shown out of the code that loads
 * up front.
 *
 * The wrapper passes its arguments and attributes through to the loaded
 * component. It does not pass blocks through. Once the code has loaded, later
 * renders show the component straight away. If loading fails, an inline error
 * is shown and the next render tries again.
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
  { loading: Loading = LoadingSpinner }: LazyComponentOptions = {}
): ComponentLike<S> {
  let loaded: Forwarding | undefined;
  let promise: Promise<Forwarding> | undefined;

  const load = () =>
    loaded ??
    (promise ??= loader().then(
      (module) => (loaded = module.default as unknown as Forwarding),
      (error) => {
        promise = undefined;
        throw error;
      }
    ));

  return class LazyComponent extends Component<ForwardingSignature> {
    <template>
      <DAsyncContent @asyncData={{load}}>
        <:loading>
          {{#if Loading}}
            <Loading />
          {{/if}}
        </:loading>
        <:content as |LoadedComponent|>
          {{#let (curryComponent LoadedComponent this.args) as |Loaded|}}
            <Loaded ...attributes />
          {{/let}}
        </:content>
      </DAsyncContent>
    </template>
  } as unknown as ComponentLike<S>;
}
