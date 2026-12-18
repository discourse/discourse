import DiscourseRoute from "discourse/routes/discourse";

export default class AdminUsersListShowRoute extends DiscourseRoute {
  queryParams = {
    username: { refreshModel: true },
  };

  setupController(controller, model, transition) {
    super.setupController(...arguments);

    const { queryParams } = transition.to;

    // a new object on every setup remounts the list with fresh state
    controller.list = {
      query: transition.to.params.filter,
      filter: queryParams.filter ?? queryParams.username,
      order: queryParams.order,
      asc: queryParams.asc,
      accountType: queryParams.account_type,
      activation: queryParams.activation,
    };
  }
}
