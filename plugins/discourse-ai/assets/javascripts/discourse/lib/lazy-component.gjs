import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { waitForPromise } from "@ember/test-waiters";
import curryComponent from "ember-curry-component";

/**
 * Wraps a component so its code loads the first time it renders. The wrapper
 * renders nothing until the code is loaded, then passes all of its arguments
 * and attributes through. Blocks are not passed through.
 *
 * @param {() => Promise<{ default: Component }>} loader - calls `import()` with a literal path
 * @returns {Component}
 */
export default function lazyComponent(loader) {
  let loaded;
  let promise;

  return class LazyComponent extends Component {
    @tracked component = loaded;

    constructor() {
      super(...arguments);

      if (!this.component) {
        promise ??= waitForPromise(
          loader().then((module) => (loaded = module.default))
        );
        promise.then((component) => {
          if (!this.isDestroying) {
            this.component = component;
          }
        });
      }
    }

    <template>
      {{#if this.component}}
        {{#let (curryComponent this.component this.args) as |Loaded|}}
          <Loaded ...attributes />
        {{/let}}
      {{/if}}
    </template>
  };
}
