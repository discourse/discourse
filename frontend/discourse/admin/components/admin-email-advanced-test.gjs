import Component from "@glimmer/component";
import { Textarea } from "@ember/component";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import { i18n } from "discourse-i18n";

// Parses a pasted email like incoming mail.
export default class AdminEmailAdvancedTest extends Component {
  @service("email-advanced-test") state;

  <template>
    <DPageSubheader
      @descriptionLabel={{i18n
        "admin.config.email.sub_pages.advanced_test.header_description"
      }}
    />

    <div class="email-advanced-test">
      <label for="email">{{i18n "admin.email.advanced_test.email"}}</label>
      <Textarea class="email-body" name="email" @value={{this.state.email}} />
      <DButton
        class="btn-default"
        @action={{this.state.run}}
        @label="admin.email.advanced_test.run"
      />
    </div>

    <DConditionalLoadingSpinner @condition={{this.state.loading}}>
      {{#if this.state.format}}
        <hr />
        <div class="text">
          <h3>{{i18n "admin.email.advanced_test.text"}}</h3>
          <pre class="full-reason">{{trustHTML this.state.text}}</pre>
        </div>
        <hr />
        <div class="elided">
          <h3>{{i18n "admin.email.advanced_test.elided"}}</h3>
          <pre class="full-reason">{{trustHTML this.state.elided}}</pre>
        </div>
      {{/if}}
    </DConditionalLoadingSpinner>
  </template>
}
