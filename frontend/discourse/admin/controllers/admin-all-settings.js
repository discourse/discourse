import Controller from "@ember/controller";

export default class AdminAllSettingsController extends Controller {
  queryParams = ["filter", "tab"];
  filter = null;
  tab = null;
}
