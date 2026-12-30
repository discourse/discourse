import { isValidIpAddress } from "discourse/admin/lib/ip-address-list";

const SITE_DEFAULT = "default";

export function ipFormData(entries = [SITE_DEFAULT], invalid = false) {
  const ipAddresses = entries.filter((ip) => ip !== SITE_DEFAULT);
  const inherits = entries.includes(SITE_DEFAULT);
  // Don't silently activate the surviving entries of a malformed key.
  let ipMode;
  if (ipAddresses.length || invalid) {
    ipMode = inherits ? "extend" : "only";
  } else {
    ipMode = inherits ? "site" : "block";
  }
  return { ipMode, ipAddresses };
}

export function includesSiteDefault(mode) {
  return mode === "site" || mode === "extend";
}

export function includesCustomIps(mode) {
  return mode === "only" || mode === "extend";
}

export function allowedIpsFor(
  { ipMode, ipAddresses },
  defaults = [SITE_DEFAULT]
) {
  const ips = includesCustomIps(ipMode) ? ipAddresses : [];
  return includesSiteDefault(ipMode) ? [...ips, ...defaults] : ips;
}

export function allowsAnyIp(entries = []) {
  const all = entries.filter((ip) => ip.endsWith("/0") && isValidIpAddress(ip));
  return (
    all.some((ip) => ip.includes(":")) && all.some((ip) => !ip.includes(":"))
  );
}

export function ipAccess(data, defaults = []) {
  const effective = allowedIpsFor(data, defaults);
  if (!effective.length) {
    return "blocked";
  }
  return allowsAnyIp(effective) ? "any" : "restricted";
}
