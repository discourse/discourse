import { module, test } from "qunit";
import { cleanTagName, sortTagRows } from "discourse/lib/tag-name";
import cleanParity from "discourse/tests/fixtures/tag-clean-parity.json";

module("Unit | Lib | tag-name", function () {
  test("cleanTagName cleans every case of the shared table", function (assert) {
    const mismatches = [];

    for (const row of cleanParity.cases) {
      const settings = { ...cleanParity.settings };
      for (const key of Object.keys(settings)) {
        if (key in row) {
          settings[key] = row[key];
        }
      }
      const cleaned = cleanTagName(row.input, settings);
      if (cleaned !== row.expected) {
        mismatches.push(`${row.name}: ${JSON.stringify(cleaned)}`);
      }
    }

    assert.deepEqual(mismatches, [], "every case matches the server");
  });

  test("sortTagRows puts usable rows first, alphabetically when asked", function (assert) {
    const rows = [
      { name: "zeta" },
      { name: "beta", disabled: true },
      { name: "alpha" },
    ];

    assert.deepEqual(
      sortTagRows(rows, { alphabetical: true }).map((r) => r.name),
      ["alpha", "zeta", "beta"],
      "usable rows come first, each group by name"
    );
    assert.strictEqual(
      sortTagRows(rows, { alphabetical: false }),
      rows,
      "the rows are untouched otherwise"
    );
  });

  test("sortTagRows keeps an exact match first in its group, by its stored name", function (assert) {
    const rows = [
      { name: "rock-band" },
      { name: "rock" },
      { name: "alpha" },
      { name: "rock-off", disabled: true },
      { name: "acid-rock", disabled: true },
      { name: "Rocha", original_name: "rock", disabled: true },
    ];

    assert.deepEqual(
      sortTagRows(rows, { alphabetical: true, exact: "ROCK" }).map(
        (r) => r.name
      ),
      ["rock", "alpha", "rock-band", "Rocha", "acid-rock", "rock-off"],
      "the exact match leads, ignoring case, matched by its untranslated name, and disabled rows stay last"
    );
  });
});
