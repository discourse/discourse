import { module, test } from "qunit";
import { validateIpList } from "discourse/admin/lib/ip-address-list";
import { i18n } from "discourse-i18n";

module("Unit | Lib | ip-address-list", function () {
  test("accepts empty and missing lists", function (assert) {
    assert.strictEqual(validateIpList([]), null, "empty array is valid");
    assert.strictEqual(validateIpList(null), null, "null is valid");
    assert.strictEqual(validateIpList(undefined), null, "undefined is valid");
  });

  test("accepts valid IPv4, IPv6, and CIDR entries", function (assert) {
    const validEntries = [
      "0.0.0.0/0",
      "::/0",
      "192.0.2.1",
      "198.51.100.0/24",
      "255.255.255.255/32",
      "::1",
      "::1/128",
      "2001:db8::1",
      "2001:DB8::/32",
      "2001:0db8:0000:0000:0000:0000:0000:0001",
      "::ffff:192.0.2.128",
      "::ffff:192.0.2.128/96",
    ];

    assert.strictEqual(
      validateIpList(validEntries),
      null,
      "all standard IPv4/IPv6 addresses and CIDRs pass"
    );
  });

  test("rejects invalid IPv4, IPv6, CIDR, zone ID, and default entries with offending value", function (assert) {
    const invalidEntries = [
      "default",
      "localhost",
      "bogus",
      "192.0.2.256",
      "01.2.3.4",
      "192.0.2.1/33",
      "192.0.2.1/",
      "/24",
      "192.0.2.1/-1",
      "192.0.2.1/24/8",
      "2001::db8::1",
      "2001:db8:::1",
      ":2001:db8::1",
      "2001:db8::/129",
      "1:2:3:4:5:6:7::8",
      "2001:db8g::1",
      "fe80::1%eth0",
    ];

    for (const entry of invalidEntries) {
      assert.strictEqual(
        validateIpList(["192.0.2.1", entry, "2001:db8::/32"]),
        i18n("admin.site_settings.ip_address_list.invalid_entry", { entry }),
        `identifies "${entry}" as invalid`
      );
    }
  });

  test("rejects blank entries inside the list", function (assert) {
    assert.strictEqual(
      validateIpList(["192.0.2.1", ""]),
      i18n("admin.site_settings.ip_address_list.invalid_empty"),
      "flags an empty string entry"
    );
  });

  test("enforces the 100 entry limit", function (assert) {
    const maxAllowed = Array.from({ length: 100 }, (_, i) => `10.0.0.${i}`);
    assert.strictEqual(
      validateIpList(maxAllowed),
      null,
      "allows exactly 100 entries"
    );

    const tooMany = [...maxAllowed, "10.0.0.100"];
    assert.strictEqual(
      validateIpList(tooMany),
      i18n("admin.site_settings.ip_address_list.too_many", { max: 100 }),
      "rejects 101 entries with max count error"
    );
  });
});
