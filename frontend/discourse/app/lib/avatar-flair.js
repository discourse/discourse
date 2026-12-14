import { AUTO_GROUPS } from "discourse/lib/constants";

let _autoGroupFlair, _userGroupFlair, _noAutoFlair;

// Automatic groups whose flair depends on the user's role or trust level.
// "everyone" has no flair and "bots" flair is chosen like a regular group.
const FLAIR_AUTO_GROUP_IDS = Object.values(AUTO_GROUPS)
  .filter(
    (g) => g.id !== AUTO_GROUPS.everyone.id && g.id !== AUTO_GROUPS.bots.id
  )
  .map((g) => g.id);

export default function autoGroupFlairForUser(site, user) {
  if (!_userGroupFlair) {
    initializeUserGroupFlair(site);
  }

  if (user.flair_group_id && _userGroupFlair[user.flair_group_id]) {
    return _userGroupFlair[user.flair_group_id];
  }

  // Bots show the bots group flair or nothing, never role or trust level flair
  if (user.flair_group_id === AUTO_GROUPS.bots.id) {
    return null;
  }

  if (!_autoGroupFlair) {
    initializeAutoGroupFlair(site);
  }

  if (_noAutoFlair) {
    // No automatic groups have flair.
    return null;
  }

  if (user.admin && _autoGroupFlair[AUTO_GROUPS.admins.id]) {
    return _autoGroupFlair[AUTO_GROUPS.admins.id];
  }

  if (user.moderator && _autoGroupFlair[AUTO_GROUPS.moderators.id]) {
    return _autoGroupFlair[AUTO_GROUPS.moderators.id];
  }

  if ((user.admin || user.moderator) && _autoGroupFlair[AUTO_GROUPS.staff.id]) {
    return _autoGroupFlair[AUTO_GROUPS.staff.id];
  }

  let trustLevel = user.trust_level || user.trustLevel;

  if (trustLevel) {
    for (let i = trustLevel; i >= 0; i--) {
      const group = AUTO_GROUPS[`trust_level_${i}`];
      if (group && _autoGroupFlair[group.id]) {
        return _autoGroupFlair[group.id];
      }
    }
  }
}

export function resetFlair() {
  _autoGroupFlair = null;
  _userGroupFlair = null;
  _noAutoFlair = null;
}

function initializeUserGroupFlair(site) {
  _userGroupFlair = {};

  Object.values(site.groupsById || {}).forEach((group) => {
    if (
      !FLAIR_AUTO_GROUP_IDS.includes(group.id) &&
      (group.flair_url || group.flair_bg_color)
    ) {
      _userGroupFlair[group.id] = {
        flair_name: group.name.replace(/_/g, " "),
        flair_url: group.flair_url,
        flair_bg_color: group.flair_bg_color,
        flair_color: group.flair_color,
      };
    }
  });
}

function initializeAutoGroupFlair(site) {
  _autoGroupFlair = {};
  _noAutoFlair = true;

  FLAIR_AUTO_GROUP_IDS.forEach((groupId) => {
    const group = site.groupsById[groupId];
    if (group?.flair_url) {
      _noAutoFlair = false;
      _autoGroupFlair[groupId] = {
        flair_name: group.name.replace(/_/g, " "),
        flair_url: group.flair_url,
        flair_bg_color: group.flair_bg_color,
        flair_color: group.flair_color,
      };
    }
  });
}
