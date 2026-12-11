import { i18n } from "discourse-i18n";

export default async function privateMessageRecipients(topic, dialog) {
  await topic.reload();

  const {
    reply_direct_usernames,
    reply_unavailable_usernames = [],
    allowed_users,
    allowed_groups,
  } = topic.details;

  if (
    reply_unavailable_usernames.length &&
    !(await dialog.yesNoConfirm({
      message: i18n("private_message_info.unavailable_direct_recipients", {
        usernames: reply_unavailable_usernames.join(", "),
      }),
    }))
  ) {
    return null;
  }

  return [
    ...(reply_direct_usernames ?? allowed_users.map((user) => user.username)),
    ...allowed_groups.map((group) => group.name),
  ].join(",");
}
