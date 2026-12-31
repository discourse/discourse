const OPTIONS = [
  "accept",
  "add-users-to-group",
  "group",
  "groups",
  "private",
  "reminder",
  "renew",
  "renew-start",
  "revoke",
  "version",
];

const rule = {
  tag: "policy",

  wrap(token, info) {
    if (!info.attrs.group && !info.attrs.groups) {
      return false;
    }

    token.attrs = [["class", "policy"]];

    // defaults to version 1 of the policy
    info.attrs.version ||= 1;

    for (const key of OPTIONS) {
      if (info.attrs[key]) {
        token.attrs.push([`data-${key}`, info.attrs[key]]);
      }
    }

    return true;
  },
};

export function setup(helper) {
  helper.allowList(["div.policy"]);

  helper.registerOptions((opts, siteSettings) => {
    opts.features.policy = !!siteSettings.policy_enabled;
  });

  helper.registerPlugin((md) => {
    md.block.bbcode.ruler.push("policy", rule);
  });
}
