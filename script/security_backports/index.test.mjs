import assert from "node:assert/strict";
import { test } from "node:test";
import { run, targets } from "./index.mjs";

const versions = {
  "2026.10": { released: true, supported: true },
  2026.7: { released: true, supported: true },
  2026.8: { released: true, supported: false },
  2026.12: { released: false, supported: true },
};

function fixture() {
  const repo = { owner: "discourse", repo: "discourse" };
  const origin = { full_name: "discourse/discourse" };
  const source = {
    user: { login: "tgxworld" },
    number: 1,
    state: "open",
    title: "SECURITY: Example",
    body: "Source description",
    base: { ref: "main" },
    head: { ref: "fix", sha: "original", repo: origin },
  };
  const context = {
    repo,
    eventName: "pull_request_target",
    payload: { pull_request: source },
  };
  const children = [];
  const merged = [];
  const checks = [];
  const refs = new Map(
    targets(versions).map((v) => ["release/" + v, "base-" + v])
  );
  const pulls = {
    list: ({ base }) =>
      base === "main" ? [source] : children.filter((p) => p.base.ref === base),
    get: async ({ pull_number: n }) => ({
      data: n === 1 ? source : children[n - 2],
    }),
    create: async ({ head, base, title, body, draft }) => {
      const child = {
        user: { login: "discoursebot" },
        head: { ref: head, repo: origin, sha: refs.get(head) },
        base: { ref: base, sha: refs.get(base) },
        title,
        body,
        draft,
        number: children.length + 2,
        state: "open",
        node_id: head,
      };
      children.push(child);
      return { data: child };
    },
    merge: async ({ pull_number: n, sha }) => {
      const pr = children[n - 2];
      assert.equal(pr.draft, false);
      assert.equal(pr.head.sha, sha);
      pr.merged = true;
      pr.merge_commit_sha = sha;
      merged.push(n);
      return { data: { merged: true, sha } };
    },
  };
  const git = {
    getRef: async ({ ref }) => ({
      data: { object: { sha: refs.get(ref.slice(6)) } },
    }),
    getCommit: async ({ commit_sha: sha }) => ({
      data: { tree: { sha: "tree-" + sha } },
    }),
  };
  const github = {
    paginate: async (fn, params) => fn(params),
    rest: {
      pulls,
      git,
      actions: {
        listWorkflowRunsForRepo: async ({ head_sha: sha }) => {
          const child = children.find((p) => p.head.sha === sha);
          return {
            data: {
              workflow_runs: ["tests", "linting"].map((id) => ({
                path: ".github/workflows/" + id + ".yml",
                head_branch: child.head.ref,
                pull_requests: [
                  {
                    number: child.number,
                    base: { sha: child.base.sha },
                  },
                ],
                status: "completed",
                conclusion: child.failed === id ? "failure" : "success",
              })),
            },
          };
        },
      },
      checks: {
        listForRef: async ({ ref }) => ({
          data: { check_runs: checks.filter((c) => c.head_sha === ref) },
        }),
        create: async (c) =>
          checks.push({ ...c, id: 1, app: { slug: "github-actions" } }),
        update: async (c) => Object.assign(checks[0], c),
      },
    },
  };
  const bot = {
    rest: {
      pulls,
      git,
      users: {
        getAuthenticated: async () => ({ data: { login: "discoursebot" } }),
      },
    },
    graphql: async (_, { id }) => {
      children.find((c) => c.node_id === id).draft = false;
    },
  };
  const apply = (pr, base, head, previous) => {
    const sha = previous || pr.head.sha + base;
    refs.set(head, sha);
    return sha;
  };
  return {
    source,
    context,
    children,
    checks,
    merged,
    refs,
    bot,
    sync: () =>
      run(
        { github, bot, context },
        versions,
        apply,
        (_, head) =>
          children.find((p) => p.head.sha === head)?.files?.[0]?.filename
      ),
    publish() {
      source.merged = true;
      source.state = "closed";
      context.payload = { pull_request: source };
      return this.sync();
    },
  };
}

test("only supported releases are targeted", () => {
  assert.deepEqual(targets(versions), ["2026.10", "2026.7"]);
  assert.throws(() => targets({}));
});

for (const [name, change] of Object.entries({
  "another author": (f) => {
    f.source.user.login = "other";
  },
  "ordinary PR": (f) => {
    f.source.title = "FIX: Example";
  },
  "foreign head": (f) => {
    f.source.head.repo = { full_name: "other/discourse" };
  },
  "different repository": (f) => {
    f.context.repo.owner = "tgxworld";
  },
  "release PR": (f) => {
    f.source.base.ref = "release/2026.10";
  },
  "another author's CI completion": (f) => {
    f.source.user.login = "other";
    f.context.payload = { workflow_run: { head_branch: "backport/2026.7/1" } };
  },
})) {
  test(name + " has no side effects", async () => {
    const f = fixture();
    change(f);
    await f.sync();
    assert.deepEqual(f.children, []);
    assert.deepEqual(f.checks, []);
    assert.deepEqual(f.merged, []);
  });
}

test("a developer can resolve a conflict on the original author's backport", async () => {
  const f = fixture();
  await f.sync();
  await f.sync();
  assert.equal(f.children.length, 2);
  const child = f.children[1];
  assert.equal(child.title, "SECURITY: Example [backport 2026.7]");
  assert.equal(
    child.body,
    "Backport of #1 to release/2026.7.\n\n---\n\nSource description"
  );
  assert.equal(child.head.ref, "backport/2026.7/1");
  f.context.actor = "another-developer";
  f.context.payload = { pull_request: child };
  child.files = [{ filename: "post.rb", patch: "+<<<<<<< HEAD" }];
  await f.sync();
  assert.equal(f.checks[0].conclusion, "failure");
  assert.match(f.checks[0].output.summary, /post.rb/);
  child.files = [];
  child.head.sha = "resolution";
  f.refs.set(child.head.ref, "resolution");
  child.failed = "tests";
  await f.sync();
  assert.equal(f.checks[0].conclusion, "failure");
  child.failed = null;
  f.context.payload = { workflow_run: { head_branch: child.head.ref } };
  await f.sync();
  assert.equal(f.checks[0].conclusion, "success");
  assert.deepEqual(f.merged, []);
  await f.publish();
  await f.publish();
  assert.deepEqual(f.merged, [2, 3]);
});

for (const [name, change] of Object.entries({
  "changed release": (f) => f.refs.set("release/2026.7", "moved"),
  "changed backport": (f) => {
    f.children[1].head.sha = "new";
  },
  "closed backport": (f) => {
    f.children[1].state = "closed";
  },
  "changed source": (f) => {
    f.source.head.sha = "new";
  },
  "failed lint rerun": (f) => {
    f.children[1].failed = "linting";
  },
  "failed readiness": (f) => {
    f.checks[0].conclusion = "failure";
  },
})) {
  test(name + " stops all merges", async () => {
    const f = fixture();
    await f.sync();
    change(f);
    await assert.rejects(f.publish());
    assert.deepEqual(f.merged, []);
  });
}

test("an unexpected squash tree stops further releases even on retry", async () => {
  const f = fixture();
  await f.sync();
  const merge = f.bot.rest.pulls.merge;
  f.bot.rest.pulls.merge = async (params) => {
    const { data } = await merge(params);
    f.children[0].merge_commit_sha = data.sha = "unexpected";
    return { data };
  };
  await assert.rejects(f.publish(), /Unexpected merge tree for #2/);
  await assert.rejects(f.publish(), /Unexpected merge tree for #2/);
  assert.deepEqual(f.merged, [2]);
});

test("a release update while marking a draft ready prevents publication", async () => {
  const f = fixture();
  await f.sync();
  const ready = f.bot.graphql;
  f.bot.graphql = async (...args) => {
    await ready(...args);
    f.refs.set("release/2026.10", "moved");
  };
  await assert.rejects(f.publish(), /Release changed for #2/);
  assert.deepEqual(f.merged, []);
});

test("a release push invalidates readiness before the release tests finish", async () => {
  const f = fixture();
  await f.sync();
  assert.equal(f.checks[0].conclusion, "success");
  f.refs.set("release/2026.7", "moved");
  f.context.eventName = "push";
  f.context.payload = { ref: "refs/heads/release/2026.7" };
  await f.sync();
  assert.equal(f.checks[0].conclusion, "failure");
});
