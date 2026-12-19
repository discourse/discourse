import { getOwner } from "@ember/owner";
import UsersList from "discourse/admin/lib/users-list";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminUsersListShowRoute extends DiscourseRoute {
  queryParams = {
    username: { refreshModel: true },
  };

  setupController(controller, model, transition) {
    super.setupController(...arguments);

    // One list for every visit, so shown emails and bulk select stay on when
    // another list opens.
    controller.list ??= new UsersList(getOwner(this));
    controller.list.setup(
      transition.to.params.filter,
      transition.to.queryParams
    );
  }
}
