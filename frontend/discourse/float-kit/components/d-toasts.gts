import Component from "@glimmer/component";
import { service } from "@ember/service";
import DToast from "discourse/float-kit/components/d-toast";
import type ToastsService from "discourse/float-kit/services/toasts";
import { i18n } from "discourse-i18n";

const MAX_VISIBLE_TOASTS = 3;

export default class DToasts extends Component {
  @service declare toasts: ToastsService;

  get visibleToasts() {
    return this.toasts.activeToasts.slice(-MAX_VISIBLE_TOASTS);
  }

  <template>
    <section
      aria-label={{i18n "user.notifications"}}
      aria-live="polite"
      class="fk-d-toasts"
      role="status"
    >
      {{#each this.visibleToasts key="id" as |toast|}}
        <DToast @toast={{toast}} @toasts={{this.toasts.activeToasts}} />
      {{/each}}
    </section>
  </template>
}
