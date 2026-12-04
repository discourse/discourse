/**
 * Turns a group setting's choices into group records for the new group picker, with their ids as
 * numbers. A group the setting shows under its own name, such as "everyone (legacy)", goes by
 * that name alone, because the picker would otherwise show the full name instead.
 *
 * @param {{ id: string, name: string }[]} choices the setting's offered groups
 * @param {object[]} groups the site's groups
 * @returns {object[]}
 */
export function settingGroupRecords(choices, groups) {
  const groupsById = new Map((groups || []).map((group) => [group.id, group]));

  return choices.map(({ id, name }) => {
    const group = groupsById.get(Number(id));
    return {
      ...group,
      id: Number(id),
      name,
      full_name: name === group?.name ? group.full_name : null,
    };
  });
}
