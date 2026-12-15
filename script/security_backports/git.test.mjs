import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { prepare } from "./git.mjs";

test("a source update preserves the developer's conflict resolution", (t) => {
  const root = mkdtempSync(join(tmpdir(), "backport-"));
  const cwd = process.cwd();
  t.after(() => {
    process.chdir(cwd);
    rmSync(root, { recursive: true, force: true });
  });
  process.chdir(root);
  function git(...args) {
    return execFileSync("git", args, { encoding: "utf8" }).trim();
  }
  function commit(file, text) {
    writeFileSync(file, text);
    git("add", file);
    git("commit", "-qm", "Edit " + file);
    return git("rev-parse", "HEAD");
  }
  git("init", "--bare", "-q", "remote");
  git("init", "-q", "-b", "main");
  git("config", "user.name", "Developer");
  git("config", "user.email", "developer@example.org");
  git("remote", "add", "origin", join(root, "remote"));
  const base = commit("post", "original\n");
  const source = {
    base: { sha: base },
    head: { sha: commit("post", "source\n") },
  };
  const updated = commit("spec", "regression\n");
  git("checkout", "-qb", "release", base);
  const release = commit("post", "release\n");
  git("push", "-q", "origin", "main", "release");
  const branch = "backport/2026.7/1";
  const first = prepare(source, release, branch);
  assert.match(git("show", first + ":post"), /<<<<<<< /);
  git("checkout", "-qb", branch, first);
  const fix = commit("post", "resolved\n");
  git("push", "-q", "origin", branch);
  source.head.sha = updated;
  const next = prepare(source, release, branch, fix);
  assert.equal(git("rev-parse", next + "^"), fix);
  assert.equal(git("show", next + ":post"), "resolved");
  assert.equal(git("show", next + ":spec"), "regression");
  assert.equal(prepare(source, release, branch, next), next);
});
