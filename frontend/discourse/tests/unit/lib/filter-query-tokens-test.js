import { module, test } from "qunit";
import {
  addFilterToken,
  groupFilterTokens,
  normalizeTagFilterSpacing,
  parseFilterToken,
  splitFilterQuery,
} from "discourse/lib/filter-query-tokens";

module("Unit | Lib | filter-query-tokens", function () {
  const tips = [
    { name: "tag:", alias: "tags:", chip_merge: { mode: "all" } },
    {
      name: "users:",
      alias: "user:",
      type: "username",
      chip_merge: { mode: "all" },
    },
    {
      name: "group:",
      alias: "groups:",
      type: "group",
      chip_merge: { mode: "all" },
    },
    {
      name: "category:",
      alias: "categories:",
      type: "category",
      chip_merge: { mode: "any" },
    },
    { name: "topic:", chip_merge: { mode: "any" } },
    { name: "locale:", chip_merge: { mode: "any" } },
    { name: "created-by:", chip_merge: { mode: "same_type" } },
    {
      name: "in:",
      chip_merge: { mode: "any", only: ["watching", "tracking"] },
    },
    {
      name: "assigned:",
      chip_merge: { mode: "any", standalone: ["*", "nobody"] },
    },
    {
      name: "event:",
      chip_merge: {
        mode: "any",
        only: ["any", "ongoing", "past"],
        wildcard: "any",
      },
    },
    {
      name: "concept:",
      alias: "concepts:",
      chip_merge: { mode: "all", quoted: true },
    },
    { name: "likes-min:", type: "number", chip_merge: { mode: "replace" } },
    { name: "created-after:", type: "date", chip_merge: { mode: "replace" } },
  ];
  function group(query, creatorKinds) {
    return groupFilterTokens(splitFilterQuery(query), tips, creatorKinds);
  }

  test("splitFilterQuery keeps quoted values together", function (assert) {
    assert.deepEqual(splitFilterQuery(`tag_group:"foo bar" status:open`), [
      `tag_group:"foo bar"`,
      "status:open",
    ]);
    assert.deepEqual(splitFilterQuery("don't stop"), ["don't", "stop"]);
    assert.deepEqual(splitFilterQuery(""), []);
    assert.deepEqual(splitFilterQuery(undefined), []);
  });

  test("ignores tag separator spaces without changing quoted text, keywords, or other filters", function (assert) {
    const query =
      'tag_group:"tag:a, b" hello, world -tags:a , b status:open tag:x+ y,z';
    assert.deepEqual(
      splitFilterQuery(query),
      [
        'tag_group:"tag:a, b"',
        "hello,",
        "world",
        "-tags:a,b",
        "status:open",
        "tag:x+y,z",
      ],
      "only tag lists are joined"
    );
    assert.strictEqual(
      normalizeTagFilterSpacing("tag:x,  "),
      "tag:x,",
      "a trailing delimiter still offers the next tag"
    );
    assert.strictEqual(
      normalizeTagFilterSpacing("tag:x, status:open"),
      "tag:x, status:open",
      "a following filter starts a new token"
    );
  });

  test("groups repeated tags at their first position and keeps their spelling", function (assert) {
    const query =
      "status:open tags:Bug -tag:junk help tag:bug+日本語 -tags:spam tag:node.js";
    assert.deepEqual(
      group(query),
      ["status:open", "tags:Bug+日本語+node.js", "-tag:junk,spam", "help"],
      "groups include and exclude independently and deduplicates tags case-insensitively"
    );
  });

  test("retains independent alternatives, exclusions of combinations, and unrecognized syntax", function (assert) {
    const query =
      "tag:a,b tags:c,d -tag:e+f tag:g -tag:h =tag:i tag:j,k+l tag: -tag:m";
    assert.deepEqual(
      group(query),
      [
        "tag:a,b",
        "tags:c,d",
        "-tag:e+f",
        "tag:g",
        "-tag:h,m",
        "=tag:i",
        "tag:j,k+l",
        "tag:",
      ],
      "only independent single exclusions are combined"
    );
  });

  test("merges participants by operator and preserves independently authored alternatives", function (assert) {
    assert.deepEqual(
      group(
        "user:a users:b groups:g group:h -users:a -user:c -groups:g -group:h"
      ),
      ["user:a+b", "groups:g+h", "-users:a,c", "-groups:g,h"]
    );
    assert.deepEqual(
      group("users:a,b users:b,c -group:g+h -group:i users:d users:d+D"),
      [
        "users:a,b",
        "users:b,c",
        "-group:g+h",
        "-group:i",
        "users:d",
        "users:d+D",
      ]
    );
    assert.deepEqual(
      addFilterToken(["groups:a,b", "-group:c"], "group:d", tips),
      ["groups:a,b,d", "-group:c"]
    );
    assert.deepEqual(
      addFilterToken(["groups:a,b", "groups:c,d"], "group:e", tips),
      ["groups:a,b", "groups:c,d", "group:e"]
    );
  });

  test("merges categories only within the same scope and keeps topic IDs in query order", function (assert) {
    assert.deepEqual(
      group(
        "category:a =category:b -category:c -=category:d categories:e:f =categories:g -category:h =-category:i"
      ),
      ["category:a,e:f", "=category:b,g", "-category:c,h", "-=category:d,i"]
    );
    assert.deepEqual(
      group(
        "topic:42,7 locale:en topic:9,42 locale:pt_BR -locale:fr -locale:es"
      ),
      ["topic:42,7,9", "locale:en,pt_BR", "-locale:fr,es"]
    );
    assert.deepEqual(group("topic:1 topic:2,invalid topic:3"), [
      "topic:1",
      "topic:2,invalid",
      "topic:3",
    ]);
  });

  test("combines only creators known to be the same kind", function (assert) {
    const kinds = new Map([
      ["me", "user"],
      ["alice", "user"],
      ["staff", "group"],
      ["mods", "group"],
    ]);
    assert.deepEqual(
      group(
        "-created-by:@Alice -created-by:staff -created-by:unknown -created-by:mods -created-by:me created-by:alice",
        kinds
      ),
      [
        "-created-by:@Alice,me",
        "-created-by:staff,mods",
        "-created-by:unknown",
        "created-by:alice",
      ]
    );
    assert.deepEqual(
      group("created-by:alice,staff created-by:alice created-by:unknown"),
      ["created-by:alice,staff", "created-by:alice", "created-by:unknown"]
    );
  });

  test("honors value-specific rules and preserves quoted separators", function (assert) {
    assert.deepEqual(
      group("-in:watching -in:pinned -in:tracking -in:bookmarked"),
      ["-in:watching,tracking", "-in:pinned", "-in:bookmarked"]
    );
    assert.deepEqual(
      group("assigned:alice assigned:* assigned:nobody assigned:staff"),
      ["assigned:alice,staff", "assigned:*", "assigned:nobody"]
    );
    assert.deepEqual(
      group("event:past event:ongoing event:any -event:past -event:ongoing"),
      ["event:any", "-event:past,ongoing"]
    );
    assert.deepEqual(
      group(
        `concept:"C++" concepts:'Auth, SSO' -concept:x -concept:"a+b" concept:x,y`
      ),
      [`concept:"C++"+'Auth, SSO'`, '-concept:x,"a+b"', "concept:x,y"]
    );
  });

  test("replaces repeated positive bounds and preserves independent conditions", function (assert) {
    assert.deepEqual(
      group(
        "likes-min:5 -likes-min:2 likes-min:0 -likes-min:9 likes-max:15 created-after:7 created-after:2025-12-01 created-after:2w created-after:3mo created-after:1y"
      ),
      [
        "likes-min:0",
        "-likes-min:2",
        "-likes-min:9",
        "likes-max:15",
        "created-after:1y",
      ]
    );
    const query =
      'created-after:bad status:open status:solved order:likes order:views tag_group:"one two" tag_group:other custom:a custom:b search terms';
    assert.deepEqual(group(query), splitFilterQuery(query));
  });

  test("parseFilterToken", function (assert) {
    assert.deepEqual(parseFilterToken("-=category:bugs"), {
      raw: "-=category:bugs",
      prefix: "-=",
      filterName: "category",
      value: "bugs",
    });
    assert.strictEqual(parseFilterToken("hello").filterName, null);
    assert.strictEqual(parseFilterToken(":oops").filterName, null);
  });
});
