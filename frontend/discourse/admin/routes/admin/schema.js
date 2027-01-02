import { service } from "@ember/service";
import { settingHomes } from "discourse/admin/lib/admin-ia-all-settings";
import SiteSetting from "discourse/admin/models/site-setting";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminSchemaRoute extends DiscourseRoute {
  @service routeHistory;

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
      featureId: settingHomes().get(params.setting_name)?.feature,
      goBackUrl: this.routeHistory.lastURL || "/admin/all-settings",
    };
  }

  titleToken() {
    return this.currentModel.setting.humanized_name;
  }
}
