import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { inspect, prepare } from "./git.mjs";

function repository(t) {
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
  return { git, commit };
}

test("a source update preserves the developer's conflict resolution", (t) => {
  const { git, commit } = repository(t);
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
  assert.equal(prepare(source, release, branch), first);
  assert.match(inspect(release, first, source.head.sha), /post/);
  assert.match(git("show", first + ":post"), /<<<<<<< /);
  git("checkout", "-qb", branch, first);
  const fix = commit("post", "resolved\n");
  git("push", "-q", "origin", branch);
  source.head.sha = updated;
  const next = prepare(source, release, branch, fix);
  assert.equal(inspect(release, next, updated), undefined);
  assert.equal(git("rev-parse", next + "^"), fix);
  assert.equal(git("show", next + ":post"), "resolved");
  assert.equal(git("show", next + ":spec"), "regression");
  assert.equal(prepare(source, release, branch, next), next);
});

test("rebasing onto main excludes unrelated changes even without the old source commit", (t) => {
  const { git, commit } = repository(t);
  const base = commit("original", "original\n");
  git("checkout", "-qb", "feature");
  const source = {
    base: { sha: base },
    head: { sha: commit("post", "first\n") },
  };
  git("checkout", "-qb", "release", base);
  const release = commit("other", "release\n");
  git("push", "-q", "origin", "main", "feature", "release");
  const branch = "backport/2026.7/1";
  const previous = prepare(source, release, branch);
  git("checkout", "-q", "main");
  source.base.sha = commit("unrelated", "only on main\n");
  git("checkout", "-qb", "rewritten");
  const removed = source.head.sha;
  source.head.sha = commit("post", "second\n");
  git("push", "-q", "origin", "main", "rewritten");
  git("push", "-q", "origin", "--delete", "feature");
  git("init", "-q", "--bare", "runner");
  const remote = join(process.cwd(), "remote");
  process.chdir("runner");
  git("remote", "add", "origin", remote);
  const next = prepare(source, release, branch, previous);
  assert.throws(() => git("cat-file", "-e", removed));
  assert.equal(git("diff", "--name-only", release, next), "post");
  assert.equal(git("show", next + ":post"), "second");
});

test("a deletion conflict requires a decision even when the file is absent from the diff", (t) => {
  const { git, commit } = repository(t);
  const base = commit("post", "original\n");
  git("rm", "-q", "post");
  const source = {
    base: { sha: base },
    head: { sha: commit("other", "source\n") },
  };
  git("checkout", "-qb", "release", base);
  const release = commit("post", "release\n");
  git("push", "-q", "origin", "main", "release");
  const first = prepare(source, release, "backport/2026.7/1");
  assert.equal(git("diff", "--name-only", release, first), "other");
  assert.match(inspect(release, first, source.head.sha), /post/);
  git("checkout", "-qb", "decision", first);
  git("commit", "-qm", "Resolve backport conflicts: " + first, "--allow-empty");
  git("push", "-q", "origin", "decision");
  assert.equal(
    inspect(release, git("rev-parse", "HEAD"), source.head.sha),
    undefined
  );
});

test("merging main and advancing the release keeps only the source changes", (t) => {
  const { git, commit } = repository(t);
  const base = commit("original", "original\n");
  git("checkout", "-qb", "feature");
  const source = {
    base: { sha: base },
    head: { sha: commit("post", "fix\n") },
  };
  git("checkout", "-qb", "release", base);
  const release = commit("other", "release\n");
  git("push", "-q", "origin", "main", "feature", "release");
  const branch = "backport/2026.7/1";
  const previous = prepare(source, release, branch);
  const advanced = commit("release-only", "new\n");
  git("checkout", "-q", "main");
  source.base.sha = commit("main-only", "unrelated\n");
  git("checkout", "-q", "feature");
  git("merge", "-q", "--no-edit", "main");
  source.head.sha = git("rev-parse", "HEAD");
  git("push", "-q", "origin", "main", "feature", "release");
  const next = prepare(source, advanced, branch, previous);
  assert.equal(git("diff", "--name-only", advanced, next), "post");
  assert.equal(inspect(advanced, next, source.head.sha), undefined);
});

test("a Markdown heading underline is not a conflict", (t) => {
  const { git, commit } = repository(t);
  const base = commit("post", "original\n");
  const source = {
    base: { sha: base },
    head: { sha: commit("notes.md", "Heading\n=======\n") },
  };
  git("push", "-q", "origin", "main");
  const first = prepare(source, base, "backport/2026.7/1");
  assert.equal(inspect(base, first, source.head.sha), undefined);
});
