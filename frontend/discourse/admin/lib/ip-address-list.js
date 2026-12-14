import { i18n } from "discourse-i18n";

export const MAX_IP_ENTRIES = 100;

export function splitIpEntries(raw) {
  return (raw ?? "").split(/[,|\s]+/).filter(Boolean);
}

export function splitIpSettingEntries(raw) {
  return (raw ?? "")
    .split(/[|,\n]/)
    .map((entry) => entry.trim())
    .filter(Boolean);
}

export function isValidIpAddress(entry) {
  if (typeof entry !== "string") {
    return false;
  }
  const match = /^([0-9a-f:.]+)(?:\/(0|[1-9]\d{0,2}))?$/i.exec(entry);
  if (!match) {
    return false;
  }

  const [, address, prefix = 0] = match;
  if (address.includes(":")) {
    // The URL parser handles IPv6 compression and embedded dotted IPv4.
    return prefix <= 128 && URL.canParse(`http://[${address}]/`);
  }

  const octets = address.split(".");
  return (
    prefix <= 32 &&
    octets.length === 4 &&
    octets.every(
      (part) => /^(0|[1-9]\d{0,2})$/.test(part) && Number(part) <= 255
    )
  );
}

export function validateIpList(entries) {
  if (!entries?.length) {
    return null;
  }
  if (entries.length > MAX_IP_ENTRIES) {
    return i18n("admin.site_settings.ip_address_list.too_many", {
      max: MAX_IP_ENTRIES,
    });
  }
  for (const entry of entries) {
    if (!entry) {
      return i18n("admin.site_settings.ip_address_list.invalid_empty");
    }
    if (!isValidIpAddress(entry)) {
      return i18n("admin.site_settings.ip_address_list.invalid_entry", {
        entry: entry.slice(0, 64),
      });
    }
  }
  return null;
}
