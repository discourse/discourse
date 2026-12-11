// Splits admin-entered IP text (comma, pipe, or whitespace separated) into
// individual IP/CIDR entries.
export function parseIpList(value) {
  if (!value) {
    return [];
  }
  return value.split(/[,|\s]+/).filter(Boolean);
}
