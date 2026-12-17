import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { Textarea } from "@ember/component";
import { action } from "@ember/object";
import { trustHTML } from "@ember/template";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

// Parses a pasted email like incoming mail: today's
// /admin/email/advanced-test and the Email › Advanced test tab.
export default class AdminEmailAdvancedTest extends Component {
  /** @type {string | null} */
  @tracked email = null;

  /** @type {string | null} */
  @tracked text = null;

  /** @type {string | null} */
  @tracked elided = null;

  /** @type {1 | 2 | null} */
  @tracked format = null;

  @tracked loading = false;

  @action
  async run() {
    this.loading = true;
    try {
      const data = await ajax("/admin/email/advanced-test", {
        type: "POST",
        data: { email: this.email },
      });
      this.text = data.text;
      this.elided = data.elided;
      this.format = data.format;
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.loading = false;
    }
  }

  <template>
    <DPageSubheader
      @descriptionLabel={{i18n
        "admin.config.email.sub_pages.advanced_test.header_description"
      }}
    />

    <div class="email-advanced-test">
      <label for="email">{{i18n "admin.email.advanced_test.email"}}</label>
      <Textarea class="email-body" name="email" @value={{this.email}} />
      <DButton
        class="btn-default"
        @action={{this.run}}
        @label="admin.email.advanced_test.run"
      />
    </div>

    <DConditionalLoadingSpinner @condition={{this.loading}}>
      {{#if this.format}}
        <hr />
        <div class="text">
          <h3>{{i18n "admin.email.advanced_test.text"}}</h3>
          <pre class="full-reason">{{trustHTML this.text}}</pre>
        </div>
        <hr />
        <div class="elided">
          <h3>{{i18n "admin.email.advanced_test.elided"}}</h3>
          <pre class="full-reason">{{trustHTML this.elided}}</pre>
        </div>
      {{/if}}
    </DConditionalLoadingSpinner>
  </template>
}
