import Component from "@glimmer/component";
import { action } from "@ember/object";
import { SECOND_FACTOR_METHODS } from "discourse/models/user";
import { i18n } from "discourse-i18n";

export default class SecondFactorForm extends Component {
  get secondFactorTitle() {
    switch (this.args.secondFactorMethod) {
      case SECOND_FACTOR_METHODS.TOTP:
        return i18n("login.second_factor_title");
      case SECOND_FACTOR_METHODS.SECURITY_KEY:
        return i18n("login.second_factor_title");
      case SECOND_FACTOR_METHODS.PASSKEY:
        return i18n("login.second_factor_title");
      case SECOND_FACTOR_METHODS.BACKUP_CODE:
        return i18n("login.second_factor_backup_title");
    }
  }

  get secondFactorDescription() {
    switch (this.args.secondFactorMethod) {
      case SECOND_FACTOR_METHODS.TOTP:
        return i18n("login.second_factor_description");
      case SECOND_FACTOR_METHODS.SECURITY_KEY:
        return i18n("login.security_key_description");
      case SECOND_FACTOR_METHODS.PASSKEY:
        return i18n("login.passkey_2fa_description");
      case SECOND_FACTOR_METHODS.BACKUP_CODE:
        return i18n("login.second_factor_backup_description");
    }
  }

  get linkText() {
    if (this.args.isLogin) {
      return this.args.secondFactorMethod === SECOND_FACTOR_METHODS.TOTP
        ? "login.second_factor_backup"
        : "login.second_factor";
    } else {
      return this.args.secondFactorMethod === SECOND_FACTOR_METHODS.TOTP
        ? "user.second_factor_backup.use"
        : "user.second_factor.use";
    }
  }

  get showToggleMethodLink() {
    return (
      this.args.backupEnabled &&
      this.args.totpEnabled &&
      this.args.secondFactorMethod !== SECOND_FACTOR_METHODS.SECURITY_KEY
    );
  }

  @action
  toggleSecondFactorMethod(event) {
    event.preventDefault();
    this.args.setSecondFactorToken("");
    this.args.setSecondFactorMethod(
      this.args.secondFactorMethod === SECOND_FACTOR_METHODS.TOTP
        ? SECOND_FACTOR_METHODS.BACKUP_CODE
        : SECOND_FACTOR_METHODS.TOTP
    );
  }

  <template>
    <div id="second-factor" ...attributes>
      <h3>{{this.secondFactorTitle}}</h3>

      <p class="second-factor__description">{{this.secondFactorDescription}}</p>

      {{yield}}

      {{#if this.showToggleMethodLink}}
        <p>
          <a
            class="toggle-second-factor-method"
            href
            {{on "click" this.toggleSecondFactorMethod}}
          >{{i18n this.linkText}}</a>
        </p>
      {{/if}}
    </div>
  </template>
}
