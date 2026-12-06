import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";

const ToggleInvitees = <template>
  <ul class="nav nav-pills invitees-type-filter">
    <li>
      <button
        aria-pressed={{if (eq @viewType "going") "true" "false"}}
        class={{dConcatClass
          "toggle-going"
          (if (eq @viewType "going") "active")
        }}
        type="button"
        {{on "click" (fn @toggle "going")}}
      >
        {{i18n
          (if
            @ended
            "discourse_post_event.occurrences.history.going"
            "discourse_post_event.models.invitee.status.going"
          )
        }}
      </button>
    </li>
    <li>
      <button
        aria-pressed={{if (eq @viewType "interested") "true" "false"}}
        class={{dConcatClass
          "toggle-interested"
          (if (eq @viewType "interested") "active")
        }}
        type="button"
        {{on "click" (fn @toggle "interested")}}
      >
        {{i18n
          (if
            @ended
            "discourse_post_event.occurrences.history.interested"
            "discourse_post_event.models.invitee.status.interested"
          )
        }}
      </button>
    </li>
    <li>
      <button
        aria-pressed={{if (eq @viewType "not_going") "true" "false"}}
        class={{dConcatClass
          "toggle-not-going"
          (if (eq @viewType "not_going") "active")
        }}
        type="button"
        {{on "click" (fn @toggle "not_going")}}
      >
        {{i18n
          (if
            @ended
            "discourse_post_event.occurrences.history.not_going"
            "discourse_post_event.models.invitee.status.not_going"
          )
        }}
      </button>
    </li>
  </ul>
</template>;

export default ToggleInvitees;
