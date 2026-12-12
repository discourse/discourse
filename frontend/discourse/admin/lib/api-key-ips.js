// Includes the site-wide default list in a key's ACL.
export const DEFAULT_ALLOWED_IPS_TOKEN = "default";

// Splits admin-entered IP text (comma, pipe, or whitespace separated) into
// individual IP/CIDR entries and "default" tokens.
export function parseIpList(value) {
  if (!value) {
    return [];
  }
  return value.split(/[,|\s]+/).filter(Boolean);
}
