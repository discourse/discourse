import { getOwner } from "@ember/owner";
import Service from "@ember/service";
import UsersList from "discourse/admin/lib/users-list";

// One users list state for the All users tab, so shown emails and bulk select
// hold on another list and after opening a user, as on today's page.
export default class AdminUsersList extends Service {
  list = new UsersList(getOwner(this));
}
