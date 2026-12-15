import { execFileSync } from "node:child_process";

function git(...args) {
  return execFileSync("git", args, {
    encoding: "utf8",
    maxBuffer: 16 * 1024 * 1024,
    stdio: ["ignore", "pipe", "pipe"],
  }).trim();
}

export function mergeTree(base, target, source) {
  try {
    return git(
      "merge-tree",
      "--write-tree",
      "--merge-base=" + base,
      target,
      source
    );
  } catch (error) {
    if (error.status !== 1 || !/^[a-f0-9]{40}\n/.test(error.stdout)) {
      throw error;
    }
    return error.stdout.split("\n")[0];
  }
}

export function prepare(source, release, branch, previous) {
  git("config", "user.name", "Discourse CI");
  git("config", "user.email", "ci@ci.invalid");
  const shallow = git("rev-parse", "--is-shallow-repository") === "true";
  git(
    "fetch",
    "--no-tags",
    ...(shallow ? ["--unshallow"] : []),
    "origin",
    source.head.sha,
    source.base.sha,
    release,
    ...(previous ? [previous] : [])
  );
  const parent = previous || release;
  const old =
    previous &&
    git(
      "log",
      "-1",
      "--format=%s",
      "--grep=^Backport source: ",
      release + ".." + previous
    ).match(/^Backport source: ([a-f0-9]{40})$/)?.[1];
  if (previous && !old) {
    throw new Error("Unmanaged backport branch " + branch);
  }
  if (
    old === source.head.sha &&
    git("merge-base", previous, release) === release
  ) {
    return previous;
  }
  const base = old || git("merge-base", source.base.sha, source.head.sha);
  let tree = mergeTree(base, parent, source.head.sha);
  const parents = ["-p", parent];
  if (previous && git("merge-base", previous, release) !== release) {
    const intermediate = git(
      "commit-tree",
      tree,
      ...parents,
      "-m",
      "Backport update"
    );
    tree = mergeTree(
      git("merge-base", previous, release),
      intermediate,
      release
    );
    parents.push("-p", release);
  }
  const commit = git(
    "commit-tree",
    tree,
    ...parents,
    "-m",
    "Backport source: " + source.head.sha
  );
  git("push", "origin", commit + ":refs/heads/" + branch);
  return commit;
}
