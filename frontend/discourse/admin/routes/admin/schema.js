import { service } from "@ember/service";
import SiteSetting from "discourse/admin/models/site-setting";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminSchemaRoute extends DiscourseRoute {
  @service routeHistory;
  @service siteSettings;

  async model(params) {
    const setting = await SiteSetting.findByName(params.setting_name);

    try {
      setting.value = JSON.parse(setting.value);
    } catch (e) {
      // eslint-disable-next-line no-console
      console.error(
        `Failed to parse plugin setting ${setting.setting} value: ${setting.value}`,
        e
      );
      setting.value = {};
    }

    setting.updateSetting = (settingName, value) => {
      return SiteSetting.update(settingName, JSON.stringify(value));
    };

    return {
      setting,
      settingName: params.setting_name,
      heading: this.siteSettings.admin_new_navigation
        ? setting.humanized_name
        : params.setting_name,
      goBackUrl:
        this.routeHistory.lastURL || "/admin/site_settings/category/required",
    };
  }

  titleToken() {
    return (
      this.siteSettings.admin_new_navigation &&
      this.currentModel.setting.humanized_name
    );
  }
}
