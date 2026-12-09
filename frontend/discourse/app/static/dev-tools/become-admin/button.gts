import type { TOC } from "@ember/component/template-only";
import { isDevelopment } from "discourse/lib/environment";
import getURL from "discourse/lib/get-url";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const BecomeAdminButton: TOC<{ Args: Record<string, never> }> = <template>
  {{#if (isDevelopment)}}
    <a
      aria-label={{i18n "dev_tools.become_admin"}}
      class="dev-tools-toolbar__link become-admin"
      href={{getURL "/session-become-admin/"}}
      title={{i18n "dev_tools.become_admin"}}
    >
      {{dIcon "key"}}
    </a>
  {{/if}}
</template>;

export default BecomeAdminButton;
