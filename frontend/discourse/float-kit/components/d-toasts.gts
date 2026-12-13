import Component from "@glimmer/component";
import { service } from "@ember/service";
import DToast from "discourse/float-kit/components/d-toast";
import type ToastsService from "discourse/float-kit/services/toasts";
import { i18n } from "discourse-i18n";

const MAX_VISIBLE_TOASTS = 3;

export default class DToasts extends Component {
  @service declare toasts: ToastsService;

  get stack() {
    const mounted = this.toasts.activeToasts.slice(-MAX_VISIBLE_TOASTS);
    return { mounted, presented: mounted.filter((toast) => !toast.dismissed) };
  }

  <template>
    <section
      aria-label={{i18n "user.notifications"}}
      aria-live="polite"
      class="fk-d-toasts"
      role="status"
    >
      {{#let this.stack as |stack|}}
        {{#each stack.mounted key="id" as |toast index|}}
          <DToast
            @presentedToasts={{stack.presented}}
            @stackIndex={{index}}
            @toast={{toast}}
          />
        {{/each}}
      {{/let}}
    </section>
  </template>
}
