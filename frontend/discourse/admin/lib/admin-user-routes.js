// While the new admin navigation is on, a user's admin pages live under
// Members › Users › All users (see `adminPageRoute`). Kept apart from
// `admin-detail-routes` because the IP lookup table links here and reviewables
// show that table, so it's part of the initial load.
export const ADMIN_USER_ROUTES = {
  adminUser: { route: "adminUserPage" },
  "adminUser.index": { route: "adminUserPage" },
  "adminUser.tl3Requirements": { route: "adminUserTl3Requirements" },
  "adminUser.badges": { route: "adminUserBadges" },
};
