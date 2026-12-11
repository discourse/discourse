export default async function privateMessageRecipients(topic) {
  await topic.reload();

  const { reply_direct_usernames, allowed_users, allowed_groups } =
    topic.details;
  return [
    ...(reply_direct_usernames ?? allowed_users.map((user) => user.username)),
    ...allowed_groups.map((group) => group.name),
  ].join(",");
}
