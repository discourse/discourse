import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { isEmpty } from "@ember/utils";
import EmailSettings from "discourse/admin/models/email-settings";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { escapeExpression } from "discourse/lib/utilities";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DTextField from "discourse/ui-kit/d-text-field";
import { i18n } from "discourse-i18n";

// Email server settings and the test email form: today's
// /admin/email/server-settings and the Email › Server tab.
export default class AdminEmailServerSettings extends Component {
  @service dialog;

  @tracked emailSettings = null;
  @tracked testEmailAddress = null;
  @tracked sendingEmail = false;
  @tracked sentTestEmailMessage = null;

  constructor() {
    super(...arguments);
    this.load();
  }

  get sendTestEmailDisabled() {
    return isEmpty(this.testEmailAddress);
  }

  async load() {
    try {
      this.emailSettings = await EmailSettings.find();
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  async sendTestEmail() {
    this.sendingEmail = true;

    try {
      const response = await ajax("/admin/email/test", {
        type: "POST",
        data: { email_address: this.testEmailAddress },
      });
      this.sentTestEmailMessage = response.sent_test_email_message;
    } catch (e) {
      if (e.jqXHR?.responseJSON?.errors) {
        this.dialog.alert({
          message: trustHTML(
            i18n("admin.email.error", {
              server_error: escapeExpression(e.jqXHR.responseJSON.errors[0]),
            })
          ),
        });
      } else {
        this.dialog.alert({ message: i18n("admin.email.test_error") });
      }
    } finally {
      this.sendingEmail = false;
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{if this.emailSettings false true}}>
      <table class="table">
        <tbody>
          <tr>
            <th>{{i18n "admin.email.delivery_method"}}</th>
            <td>{{this.emailSettings.delivery_method}}</td>
          </tr>

          {{#each this.emailSettings.settings as |s|}}
            <tr>
              <th style="width: 25%">{{s.name}}</th>
              <td>{{s.value}}</td>
            </tr>
          {{/each}}
        </tbody>
      </table>
    </DConditionalLoadingSpinner>

    <form>
      <div class="admin-controls">
        <div class="controls">
          <div class="inline-form">
            {{#if this.sendingEmail}}
              {{i18n "admin.email.sending_test"}}
            {{else}}
              <DTextField
                @placeholderKey="admin.email.test_email_address"
                @value={{this.testEmailAddress}}
              />
              <DButton
                class="btn-primary"
                type="submit"
                @action={{this.sendTestEmail}}
                @disabled={{this.sendTestEmailDisabled}}
                @label="admin.email.send_test"
              />
              {{#if this.sentTestEmailMessage}}
                <span
                  class="result-message"
                >{{this.sentTestEmailMessage}}</span>
              {{/if}}
            {{/if}}
          </div>
        </div>
      </div>
    </form>
  </template>
}
