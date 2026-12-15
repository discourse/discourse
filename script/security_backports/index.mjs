import { readFileSync } from "node:fs";
import { inspect, prepare } from "./git.mjs";

const repository = "discourse/discourse";
const checkName = "Backport Readiness";
const branchPattern = /^backport\/(\d{4}\.\d{1,2})\/([1-9]\d*)$/;

export function eligible(pr) {
  return (
    pr.user.login === "tgxworld" &&
    pr.title.startsWith("SECURITY:") &&
    pr.base.ref === "main" &&
    pr.head.repo?.full_name === repository
  );
}

export function targets(versions) {
  const releases = Object.keys(versions).filter(
    (v) => versions[v].supported === true && versions[v].released === true
  );
  if (!releases.length || releases.some((v) => !/^\d{4}\.\d{1,2}$/.test(v))) {
    throw new Error("Invalid supported release list");
  }
  return releases;
}

async function pendingWorkflows(actions, repo, pr, release) {
  const {
    number,
    head: { ref: branch, sha: revision },
  } = pr;
  const {
    data: { workflow_runs: runs },
  } = await actions.listWorkflowRunsForRepo({
    ...repo,
    head_sha: revision,
    event: "pull_request",
    per_page: 100,
  });
  return ["tests", "linting"].filter((workflow) => {
    const run = runs.find(
      (r) =>
        r.path === ".github/workflows/" + workflow + ".yml" &&
        r.head_branch === branch &&
        r.pull_requests.some(
          (p) => p.number === number && p.base.sha === release
        )
    );
    return run?.conclusion !== "success" || run.status !== "completed";
  });
}

export async function run(
  { github, bot, context },
  versions,
  apply = prepare,
  verify = inspect
) {
  const { repo, payload, eventName } = context;
  if (repo.owner + "/" + repo.repo !== repository) {
    return;
  }
  const { pulls, git, actions, checks } = github.rest;
  const getPR = async (number) =>
    (await pulls.get({ ...repo, pull_number: number })).data;
  const tip = async (branch) =>
    (await git.getRef({ ...repo, ref: "heads/" + branch })).data.object.sha;
  const list = async (params) =>
    github.paginate(pulls.list, { ...repo, ...params });
  const event = payload.pull_request;
  const branch = event?.head.ref || payload.workflow_run?.head_branch;
  const backport = branch?.match(branchPattern);
  let sources;
  if (event && event.base.ref === "main") {
    if (!eligible(event)) {
      return;
    }
    sources = [await getPR(event.number)];
  } else if (backport) {
    sources = [await getPR(Number(backport[2]))];
  } else if (eventName === "push") {
    sources = await list({ base: "main", state: "open", per_page: 100 });
  } else {
    return;
  }

  for (const source of sources.filter(eligible)) {
    const publish =
      source.merged && event?.number === source.number && event.merged;
    if (!publish && source.state !== "open") {
      continue;
    }
    const releases = targets(
      versions || JSON.parse(readFileSync("versions.json", "utf8"))
    );
    const login = (await bot.rest.users.getAuthenticated()).data.login;
    const sha = source.head.sha;
    const id = "security-backports-" + source.number;
    const { data } = await checks.listForRef({
      ...repo,
      ref: sha,
      check_name: checkName,
    });
    const check = data.check_runs.find(
      (c) => c.app?.slug === "github-actions" && c.external_id === id
    );
    if (publish) {
      await mergeBackports({
        actions,
        bot,
        repo,
        getPR,
        tip,
        source,
        check,
        releases,
        login,
      });
      continue;
    }

    if (check?.conclusion === "success" && eventName === "push") {
      const previous = JSON.parse(check.output.text.split("\n")[1]);
      if (
        releases.length === previous.length &&
        releases.every((v) => previous.some((p) => p.version === v)) &&
        !releases.some((v) => payload.ref === "refs/heads/release/" + v)
      ) {
        continue;
      }
      await checks.update({
        ...repo,
        check_run_id: check.id,
        status: "completed",
        conclusion: "failure",
        output: {
          title: "Rechecking backports",
          summary: "Verifying the current releases and backport revisions.",
        },
      });
    }
    const results = [];
    const plan = [];
    for (const version of releases) {
      const base = "release/" + version;
      const head = "backport/" + version + "/" + source.number;
      const existing = await list({
        base,
        head: repo.owner + ":" + head,
        state: "all",
      });
      let pr = existing.find((p) => p.state === "open");
      if (
        existing.length &&
        (!pr ||
          pr.user.login !== login ||
          pr.head.repo?.full_name !== repository)
      ) {
        results.push(version + " needs an open backport from the bot");
        continue;
      }
      const release = await tip(base);
      const title = source.title + " [backport " + version + "]";
      const body =
        "Backport of #" +
        source.number +
        " to " +
        base +
        ".\n\n---\n\n" +
        (source.body || "");
      if (!backport) {
        const commit = apply(source, release, head, pr?.head.sha);
        if (!pr) {
          pr = (
            await bot.rest.pulls.create({
              ...repo,
              head,
              base,
              title,
              body,
              draft: true,
            })
          ).data;
        } else if (pr.title !== title || pr.body?.trim() !== body.trim()) {
          await bot.rest.pulls.update({
            ...repo,
            pull_number: pr.number,
            title,
            body,
          });
        }
        if (pr.head.sha !== commit) {
          results.push(version + " is updating");
          continue;
        }
      }
      if (!pr) {
        results.push(version + " is missing");
        continue;
      }
      const label =
        "[" + version + " · #" + pr.number + "](" + pr.html_url + ")";
      const revision = pr.head.sha;
      const problem = verify(release, revision, sha);
      if (problem) {
        results.push(
          label +
            " " +
            problem +
            ". Run `gh pr checkout " +
            pr.number +
            "`, resolve the conflicts, commit and push."
        );
        continue;
      }
      const pending = await pendingWorkflows(actions, repo, pr, release);
      if (
        pending.length ||
        (await tip(head)) !== revision ||
        (await tip(base)) !== release
      ) {
        results.push(label + " needs verification " + pending.join(", "));
        continue;
      }
      results.push(label + " passed");
      const { data: commit } = await git.getCommit({
        ...repo,
        commit_sha: revision,
      });
      plan.push({
        number: pr.number,
        head: revision,
        base: release,
        version,
        tree: commit.tree.sha,
      });
    }
    const ready = plan.length === releases.length;
    const output = {
      title: plan.length + " of " + releases.length + " backports ready",
      summary: results.join("\n\n"),
      text: ready ? "```json\n" + JSON.stringify(plan) + "\n```" : "",
    };
    const result = {
      ...repo,
      name: checkName,
      output,
      status: "completed",
      conclusion: ready ? "success" : "failure",
    };
    if (check) {
      await checks.update({ ...result, check_run_id: check.id });
    } else {
      await checks.create({ ...result, head_sha: sha, external_id: id });
    }
  }
}

async function mergeBackports({
  actions,
  bot,
  repo,
  getPR,
  tip,
  source,
  check,
  releases,
  login,
}) {
  if (check?.conclusion !== "success") {
    throw new Error("No passing readiness check for the merged revision");
  }
  const plan = JSON.parse(check.output.text.split("\n")[1]);
  if (
    plan.length !== releases.length ||
    !releases.every((v) => plan.some((p) => p.version === v))
  ) {
    throw new Error("Supported releases changed");
  }
  async function verifyMerge(entry, sha) {
    const { data: commit } = await bot.rest.git.getCommit({
      ...repo,
      commit_sha: sha,
    });
    if (commit.tree.sha !== entry.tree) {
      throw new Error("Unexpected merge tree for #" + entry.number);
    }
  }
  async function inspect(entry) {
    const pr = await getPR(entry.number);
    if (
      pr.user.login !== login ||
      pr.head.repo?.full_name !== repository ||
      pr.head.ref !== "backport/" + entry.version + "/" + source.number ||
      pr.base.ref !== "release/" + entry.version ||
      pr.head.sha !== entry.head
    ) {
      throw new Error("Unexpected backport revision or target");
    }
    if (pr.merged) {
      await verifyMerge(entry, pr.merge_commit_sha);
      return null;
    }
    if (pr.state !== "open") {
      throw new Error("Closed or outdated backport #" + pr.number);
    }
    if ((await pendingWorkflows(actions, repo, pr, entry.base)).length) {
      throw new Error("Backport checks changed for #" + pr.number);
    }
    if ((await tip(pr.base.ref)) !== entry.base) {
      throw new Error("Release changed for #" + entry.number);
    }
    return pr;
  }
  await Promise.all(plan.map(inspect));
  for (const entry of plan) {
    let pr = await inspect(entry);
    if (!pr) {
      continue;
    }
    if (pr.draft) {
      await bot.graphql(
        "mutation($id:ID!){markPullRequestReadyForReview(input:{pullRequestId:$id}){pullRequest{isDraft}}}",
        { id: pr.node_id }
      );
      pr = await inspect(entry);
      if (!pr) {
        continue;
      }
    }
    const { data } = await bot.rest.pulls.merge({
      ...repo,
      pull_number: pr.number,
      sha: entry.head,
      merge_method: "squash",
    });
    if (!data.merged) {
      throw new Error(data.message);
    }
    await verifyMerge(entry, data.sha);
  }
}
