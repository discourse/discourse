import AdminUserPageRoute from "discourse/admin/routes/admin-user-page";

// Today's TL3 requirements page (adminUser.tl3Requirements) under the All
// users tab.
export default class AdminUserTl3RequirementsRoute extends AdminUserPageRoute {
  setupController(controller, model) {
    controller.set("model", model);
  }
}
