import { cached } from "@glimmer/tracking";
import { trustHTML } from "@ember/template";
import { ajax } from "discourse/lib/ajax";
import escape from "discourse/lib/escape";
import getURL from "discourse/lib/get-url";
import SiteSettingComponent from "./site-setting.gjs";

export default class ThemeTranslation extends SiteSettingComponent {
  trackChanges = false;

  get setting() {
    return this.args.translation;
  }

  @cached
  get definition() {
    const { key } = this.args.translation;

    return { ...this.args.translation.definition, key, label: key };
  }

  get settingName() {
    return this.args.translation.key;
  }

  // Translation keys have no spaces: let them wrap after dots and underscores
  // instead of in the middle of a word.
  get settingHeading() {
    return trustHTML(
      escape(this.args.translation.key).replace(/[._]/g, "$&<wbr>")
    );
  }

  _save() {
    const translations = {
      [this.args.translation.key]: this.buffered.get("value"),
    };

    return ajax(getURL(`/admin/themes/${this.args.model.id}`), {
      type: "PUT",
      data: { theme: { translations, locale: this.args.model.locale } },
    });
  }
}
