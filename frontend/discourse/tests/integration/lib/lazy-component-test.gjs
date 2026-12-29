import { tracked } from "@glimmer/tracking";
import { render, rerender, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import lazyComponent from "discourse/lib/lazy-component";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

const Greeting = <template>
  <p class="greeting" ...attributes>Hello {{@name}}</p>
</template>;

function deferredLoader() {
  let resolve;
  let calls = 0;
  const promise = new Promise((r) => (resolve = r));
  return {
    loader: () => {
      calls++;
      return promise;
    },
    resolve: () => resolve({ default: Greeting }),
    get calls() {
      return calls;
    },
  };
}

module("Integration | Lib | lazy-component", function (hooks) {
  setupRenderingTest(hooks);

  test("forwards the default block only when provided", async function (assert) {
    const Panel = <template>
      <div ...attributes>
        {{#if (has-block)}}
          {{yield (hash label=@label)}}
        {{else}}
          No block
        {{/if}}
      </div>
    </template>;
    const loader = sinon.stub().resolves({ default: Panel });
    const LazyPanel = lazyComponent(loader);
    const label = tracked("Open");

    await render(
      <template>
        <LazyPanel class="panel" @label={{label.value}} as |controls|>
          {{controls.label}}
        </LazyPanel>
        <LazyPanel class="empty" />
      </template>
    );

    assert.true(loader.calledOnce, "both instances share the import");
    assert
      .dom(".panel")
      .hasText("Open", "the block receives the yielded value");
    assert.dom(".empty").hasText("No block", "a missing block stays absent");

    label.value = "Close";
    await rerender();
    assert.dom(".panel").hasText("Close", "the yielded value stays reactive");
  });

  test("a new instance retries a failed import", async function (assert) {
    const loader = sinon.stub().resolves({ default: Greeting });
    loader.onFirstCall().rejects(new Error("Failed to load"));
    sinon.stub(console, "error");
    const LazyGreeting = lazyComponent(loader);

    await render(<template><LazyGreeting @name="Sam" /></template>);
    assert.dom(".alert-error").exists("the first load reports the error");

    await render(<template><LazyGreeting @name="Sam" /></template>);
    assert.dom(".greeting").hasText("Hello Sam", "the next load succeeds");
  });

  test("shows a delayed spinner, then renders the component with its arguments and attributes", async function (assert) {
    const deferred = deferredLoader();
    const LazyGreeting = lazyComponent(deferred.loader);

    const renderPromise = render(
      <template><LazyGreeting class="extra" @name="Sam" /></template>
    );
    await new Promise((r) => setTimeout(r, 0));

    assert.dom(".loading-container.--delayed .spinner").exists();
    assert.dom(".greeting").doesNotExist();

    deferred.resolve();
    await renderPromise;

    assert.dom(".spinner").doesNotExist();
    assert.dom(".greeting.extra").hasText("Hello Sam");
  });

  test("renders nothing while loading when `loading` is null", async function (assert) {
    const deferred = deferredLoader();
    const LazyGreeting = lazyComponent(deferred.loader, { loading: null });

    const renderPromise = render(
      <template>
        <div class="host"><LazyGreeting @name="Sam" /></div>
      </template>
    );
    await new Promise((r) => setTimeout(r, 0));

    assert.dom(".host").hasNoText();
    assert.dom(".spinner").doesNotExist();

    deferred.resolve();
    await renderPromise;

    assert.dom(".greeting").hasText("Hello Sam");
  });

  test("renders a custom loading component", async function (assert) {
    const deferred = deferredLoader();
    const Loading = <template><span class="custom-loading" /></template>;
    const LazyGreeting = lazyComponent(deferred.loader, { loading: Loading });

    const renderPromise = render(<template><LazyGreeting /></template>);
    await new Promise((r) => setTimeout(r, 0));

    assert.dom(".custom-loading").exists();

    deferred.resolve();
    await renderPromise;

    assert.dom(".custom-loading").doesNotExist();
  });

  test("keeps arguments reactive", async function (assert) {
    const deferred = deferredLoader();
    const LazyGreeting = lazyComponent(deferred.loader);
    deferred.resolve();

    const name = tracked("Sam");

    await render(<template><LazyGreeting @name={{name.value}} /></template>);
    assert.dom(".greeting").hasText("Hello Sam");

    name.value = "Alex";
    await settled();
    assert.dom(".greeting").hasText("Hello Alex");
  });

  test("loads once and renders straight away after that", async function (assert) {
    const deferred = deferredLoader();
    const LazyGreeting = lazyComponent(deferred.loader);
    deferred.resolve();

    const show = tracked(true);

    await render(
      <template>{{#if show.value}}<LazyGreeting @name="Sam" />{{/if}}</template>
    );

    show.value = false;
    await settled();
    show.value = true;
    await rerender();

    assert.dom(".spinner").doesNotExist();
    assert.dom(".greeting").hasText("Hello Sam");
    assert.strictEqual(deferred.calls, 1, "calls the loader once");
  });
});
