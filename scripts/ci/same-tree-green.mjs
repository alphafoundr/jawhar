#!/usr/bin/env node
// Did this workflow already pass on exactly these files? (Khalid, 2026-12-22: stop paying for repeat runs.)
// Vendor unchanged as scripts/ci/same-tree-green.mjs. How to wire it: docs/ci-runners.md, rule 9.
//
// A pull request is tested, merged, and then the default branch runs the same jobs on the same files. The `same-tree` job runs this on a push and
// writes `green=true` when all of this holds:
//   1. an earlier run of the same workflow in this repository was green, and its commit has the same git tree
//   2. for a pull request run: its head already contained the commit the merge landed on, so the merged files it tested
//      are these files
//   3. every job of that run passed. A draft skips jobs, so it does not count
// A run on direct machines counts the same way: the commit status boat/<workflow>, which scripts/direct-ci.mjs of the
// library writes only when every job of the workflow passed (2026-12-24). Rules 1 and 2 hold for its commit. The job
// needs `statuses: read` and `pull-requests: read`, and runs on a pull request that is ready for review too.
// Anything else, an API error included, writes `green=false` and the jobs run. It never fails the workflow.
import { appendFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';

/** The green status of a direct run on this commit, or on the pull request head it was made from. */
async function findDirectRun({ get, repo, sha, tree, base, merged, workflow }) {
  const context = `boat/${workflow.replace(/\.ya?ml$/, '')}`;
  // On a pull request GitHub tests a merge commit, whose second parent is the head.
  const heads = merged ? [merged] : (await get(`/commits/${sha}/pulls`)).filter(p => p.merge_commit_sha === sha && p.head.repo?.full_name === repo).map(p => p.head.sha);
  for (const head of [sha, ...heads]) {
    const { statuses } = await get(`/commits/${head}/status?per_page=100`);
    if (!statuses.some(s => s.context === context && s.state === 'success')) continue;
    if (head !== sha) {
      if ((await get(`/commits/${head}`)).commit.tree.sha !== tree) continue;
      if (!base || (await get(`/compare/${base}...${head}`)).behind_by !== 0) continue;
    }
    return { id: head, html_url: `https://github.com/${repo}/commit/${head} (${context})` };
  }
  return null;
}

/** @param get reads a GitHub API path below /repos/<owner>/<repo> and returns the parsed body. */
export async function findGreenRun({ get, repo, sha, workflow, runId, ownJob, manualIsFull = false, directOnly = false }) {
  const commit = await get(`/commits/${sha}`);
  const tree = commit.commit.tree.sha;
  const base = commit.parents[0]?.sha;
  const direct = await findDirectRun({ get, repo, sha, tree, base, merged: commit.parents[1]?.sha, workflow });
  if (direct) return { run: direct };
  // Where a push tests more than a pull request, an earlier GitHub run proves too little.
  if (directOnly) return { reason: 'no direct run passed on these files' };
  const { workflow_runs: runs } = await get(`/actions/workflows/${workflow}/runs?status=success&per_page=50`);
  const same = runs.filter(r => String(r.id) !== String(runId) && r.head_commit?.tree_id === tree && r.head_repository?.full_name === repo);
  if (!same.length) return { reason: `no green run of ${workflow} has tree ${tree}` };
  let reason = '';
  for (const run of same) {
    // A manual run can leave jobs or tests out through its inputs, so it counts only where the workflow has none.
    if (!['pull_request', 'push', ...(manualIsFull ? ['workflow_dispatch'] : [])].includes(run.event)) { reason = `run ${run.id} was started by ${run.event}`; continue; }
    if (run.event === 'pull_request') {
      if (!base) { reason = 'this commit has no parent'; continue; }
      const { behind_by: behind } = await get(`/compare/${base}...${run.head_sha}`);
      if (behind !== 0) { reason = `the branch of run ${run.id} lacked ${behind} commit(s) of the default branch`; continue; }
    }
    const { jobs } = await get(`/actions/runs/${run.id}/jobs?per_page=100`);
    const others = jobs.filter(j => j.name !== ownJob);
    const not = others.filter(j => j.conclusion !== 'success');
    if (!others.length || not.length) { reason = `run ${run.id} did not pass every job (${not.map(j => `${j.name}: ${j.conclusion}`).join(', ') || 'no jobs'})`; continue; }
    return { run };
  }
  return { reason };
}

async function main() {
  const { GITHUB_REPOSITORY: repo, GITHUB_SHA: sha, GITHUB_TOKEN: token, GITHUB_RUN_ID: runId, GITHUB_JOB: ownJob, GITHUB_OUTPUT: output, GITHUB_STEP_SUMMARY: summary } = process.env;
  const api = process.env.GITHUB_API_URL ?? 'https://api.github.com';
  const workflow = process.env.GITHUB_WORKFLOW_REF?.split('@')[0].split('/').pop();
  const get = async path => {
    const res = await fetch(`${api}/repos/${repo}${path}`, { headers: { authorization: `Bearer ${token}`, accept: 'application/vnd.github+json' }, signal: AbortSignal.timeout(20_000) });
    if (!res.ok) throw new Error(`GET ${path.split('?')[0]} answered ${res.status}`);
    return res.json();
  };
  let found;
  try { found = await findGreenRun({ get, repo, sha, workflow, runId, ownJob, manualIsFull: process.env.SAME_TREE_MANUAL_IS_FULL === 'true', directOnly: process.env.SAME_TREE_DIRECT_ONLY === 'true' }); } catch (error) { found = { reason: `could not tell: ${error.message}` }; }
  const text = found.run ? `The same files already passed every job in ${found.run.html_url}. The jobs are skipped.` : `The jobs run: ${found.reason}.`;
  console.log(text);
  if (output) appendFileSync(output, `green=${Boolean(found.run)}\n`);
  if (summary) appendFileSync(summary, `${text}\n`);
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) await main();
