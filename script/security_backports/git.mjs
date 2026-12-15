import { execFileSync } from "node:child_process";

function git(...args) {
  return execFileSync("git", args, {
    encoding: "utf8",
    maxBuffer: 16 * 1024 * 1024,
    stdio: ["ignore", "pipe", "pipe"],
  }).trim();
}

function fetch(...commits) {
  const shallow = git("rev-parse", "--is-shallow-repository") === "true";
  git(
    "fetch",
    "--no-tags",
    ...(shallow ? ["--unshallow"] : []),
    "origin",
    ...commits
  );
}

function mergeTree(base, target, source) {
  git("update-ref", "refs/backport/target", target);
  git("update-ref", "refs/backport/source", source);
  try {
    const tree = git(
      "merge-tree",
      "--write-tree",
      "--name-only",
      "-z",
      "--merge-base=" + base,
      "refs/backport/target",
      "refs/backport/source"
    );
    return { tree: tree.split("\0")[0], conflicts: [] };
  } catch (error) {
    if (error.status !== 1 || !/^[a-f0-9]{40}\0/.test(error.stdout)) {
      throw error;
    }
    const [tree, ...conflicts] = error.stdout.split("\0\0")[0].split("\0");
    if (!conflicts.length) throw error;
    return { tree, conflicts };
  }
}

function marker(release, head) {
  const sha = git(
    "log",
    "--first-parent",
    "-1",
    "--format=%H",
    "--grep=^Backport source: ",
    release + ".." + head
  );
  if (!sha) {
    throw new Error("Unmanaged backport branch");
  }
  const [subject, metadata] = git("show", "-s", "--format=%B", sha).split(
    "\n\n"
  );
  const source = subject.match(/^Backport source: ([a-f0-9]{40})$/)?.[1];
  if (!source || !metadata) {
    throw new Error("Invalid backport metadata");
  }
  const { release: base, initial, conflicts } = JSON.parse(metadata);
  return { sha, source, release: base, initial, conflicts };
}

export function prepare(source, release, branch, previous) {
  git("config", "user.name", "Discourse CI");
  git("config", "user.email", "ci@ci.invalid");
  const ref = "refs/heads/" + branch;
  const head = previous || git("ls-remote", "origin", ref).split("\t")[0];
  fetch(source.head.sha, source.base.sha, release, ...(head ? [head] : []));
  const old = head && marker(release, head);
  if (head && !previous) {
    const original = mergeTree(
      git("merge-base", source.base.sha, source.head.sha),
      release,
      source.head.sha
    );
    if (
      old.sha !== head ||
      !old.initial ||
      old.source !== source.head.sha ||
      old.release !== release ||
      git("rev-parse", head + "^") !== release ||
      original.tree !== git("rev-parse", head + "^{tree}") ||
      JSON.stringify(original.conflicts) !== JSON.stringify(old.conflicts)
    ) {
      throw new Error("Unexpected existing branch " + branch);
    }
  }
  if (old && old.source === source.head.sha && old.release === release) {
    return head;
  }
  const base = git("merge-base", source.base.sha, source.head.sha);
  const current = mergeTree(base, release, source.head.sha);
  const parents = ["-p", head || release];
  let tree = current.tree;
  let conflicts = current.conflicts;
  if (old) {
    const original = old.initial ? old.sha : git("rev-parse", old.sha + "^2");
    const generated = git(
      "commit-tree",
      current.tree,
      "-p",
      release,
      "-m",
      "Apply the current source diff"
    );
    const updated = mergeTree(original, head, generated);
    tree = updated.tree;
    conflicts = [
      ...new Set([
        ...updated.conflicts,
        ...current.conflicts.filter(
          (path) =>
            !git(
              "--literal-pathspecs",
              "diff",
              "--name-only",
              generated,
              tree,
              "--",
              path
            )
        ),
      ]),
    ];
    parents.push("-p", generated);
  }
  const message = "Backport source: " + source.head.sha;
  const metadata = JSON.stringify({ release, initial: !old, conflicts });
  const commit = git(
    "commit-tree",
    tree,
    ...parents,
    "-m",
    message,
    "-m",
    metadata
  );
  git("push", "origin", commit + ":" + ref);
  return commit;
}

export function inspect(release, head, source) {
  fetch(release, head);
  const record = marker(release, head);
  if (
    record.source !== source ||
    record.release !== release ||
    git("merge-base", release, head) !== release
  ) {
    return "needs the current source and release";
  }
  const acknowledgement = "Resolve backport conflicts: " + record.sha;
  const confirmed = git("log", "--format=%s", record.sha + ".." + head)
    .split("\n")
    .includes(acknowledgement);
  const unresolved = confirmed
    ? []
    : record.conflicts.filter(
        (path) =>
          !git(
            "--literal-pathspecs",
            "diff",
            "--name-only",
            record.sha,
            head,
            "--",
            path
          )
      );
  const markers = git(
    "diff",
    "--name-only",
    "-G",
    "^(<<<<<<< |>>>>>>> )",
    release,
    head
  );
  if (markers || unresolved.length) {
    const paths = new Set([
      ...unresolved,
      ...markers.split("\n").filter(Boolean),
    ]);
    return (
      "needs conflict resolution in " +
      [...paths].map((p) => "`" + p + "`").join(", ") +
      (unresolved.length && !markers
        ? ". To keep the current files, commit with `git commit --allow-empty -m '" +
          acknowledgement +
          "'`."
        : "")
    );
  }
}
