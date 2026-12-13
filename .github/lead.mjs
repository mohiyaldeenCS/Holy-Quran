// Runs one cycle of the autonomous lead (D-203) inside the `lead` workflow
// (.github/workflows/lead.yml). The model plans, delegates and merges through
// the tools below, which hold the merge and spending rules. The GitHub token
// is read from a file that is deleted before the model starts and is used only
// by fetch inside this process, never in a child's environment; a model with
// the runner's sudo could still find it, so no text from outside the
// repository's own runs and its owner reaches the model.
// The ledger that keeps the owner's cap is computed here from the run logs and
// kept in the tracking issue.
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { appendFileSync, readFileSync, rmSync } from 'node:fs';
import { query, tool, createSdkMcpServer } from '@anthropic-ai/claude-agent-sdk';
import { z } from 'zod';

const run = promisify(execFile);
const env = process.env;
const repo = env.GITHUB_REPOSITORY;
const owner = repo?.split('/')[0];
const issue = Number(env.LEAD_ISSUE);
const totalCap = Number(env.LEAD_TOTAL_CAP_USD);
const start = env.LEAD_START;
const defaultCycleCap = Number(env.LEAD_CYCLE_CAP_USD);
const model = env.LEAD_MODEL;
const effort = env.LEAD_EFFORT;
const resume = env.LEAD_RESUME === 'true';
const runId = env.GITHUB_RUN_ID;
const cycleMinutes = Number(env.LEAD_CYCLE_MINUTES || 300);
const startedAt = Date.now();
const deadline = startedAt + cycleMinutes * 60_000;
let cycleCap = defaultCycleCap;

const token = readFileSync(env.LEAD_TOKEN_FILE, 'utf8').trim();
rmSync(env.LEAD_TOKEN_FILE, { force: true });

const MAX_AGENT_BUDGET = 50;
const MAX_PARALLEL_AGENTS = 4;
const MIN_TO_CONTINUE = 3;
const CI_CHECK = 'Format, analyze, test';
const LEDGER_RE = /<!-- lead-ledger:([A-Za-z0-9+/=]+) -->/g;
const BUDGET_RE = /\n*\*\*الميزانية:\*\*[^\n]*/g;
const COST_MARKER = '##lead-cost##';
const COST_MARKER_RE = /##lead-cost## ([0-9.]+)/;
// The one run from before the marker existed: the key check of D-202.
const LEGACY_RUN = '48691137550';
const LEGACY_COST_RE = /result: [a-z_]+, estimated cost \$([0-9.]+)/;
const VERDICT_RE = /VERDICT: (READY|NOT READY|CONFORMS|DOES NOT CONFORM)\b/g;
const TRUSTED_BOT = 'github-actions[bot]';

for (const [name, value] of Object.entries({ repo, token, issue, totalCap, start, defaultCycleCap, model, effort })) {
  if (!value) {
    console.error(`lead: ${name} is not set`);
    process.exit(1);
  }
}

async function request(method, path, body, { text = false } = {}) {
  const response = await fetch(`https://api.github.com/${path}`, {
    method,
    headers: {
      Authorization: `Bearer ${token}`,
      Accept: 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
      'User-Agent': 'holy-quran-lead',
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  if (!response.ok) throw new Error(`${method} ${path}: ${response.status} ${(await response.text()).slice(0, 300)}`);
  const content = await response.text();
  if (text) return content;
  return content ? JSON.parse(content) : null;
}

const api = (path) => request('GET', path);
const logOf = (jobId) => request('GET', `repos/${repo}/actions/jobs/${jobId}/logs`, null, { text: true });
const dispatch = (file, ref, inputs) => request('POST', `repos/${repo}/actions/workflows/${file}/dispatches`, { ref, inputs });
const comment = (number, body) => request('POST', `repos/${repo}/issues/${number}/comments`, { body });

function costIn(log, id) {
  const match = COST_MARKER_RE.exec(log) ?? (String(id) === LEGACY_RUN ? LEGACY_COST_RE.exec(log) : null);
  return match ? Number(match[1]) : null;
}

async function allPages(path) {
  const items = [];
  for (let page = 1; page <= 30; page++) {
    const batch = await api(`${path}${path.includes('?') ? '&' : '?'}per_page=100&page=${page}`);
    items.push(...batch);
    if (batch.length < 100) break;
  }
  return items;
}
const minutesLeft = () => Math.max(0, Math.round((deadline - Date.now()) / 60_000));
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

// ---- Ledger -------------------------------------------------------------

let ledger = { costs: {}, stopped: false, stopReason: '' };
let issueBody = '';

async function loadLedger() {
  const data = await api(`repos/${repo}/issues/${issue}`);
  issueBody = data.body ?? '';
  const matches = [...issueBody.matchAll(LEDGER_RE)];
  if (matches.length) {
    const last = matches[matches.length - 1][1];
    ledger = { ...ledger, ...JSON.parse(Buffer.from(last, 'base64').toString('utf8')) };
  }
}

const visibleText = (body) => body.replace(LEDGER_RE, '').replace(BUDGET_RE, '').trim();

async function saveIssue(visible) {
  const marker = `<!-- lead-ledger:${Buffer.from(JSON.stringify(ledger)).toString('base64')} -->`;
  issueBody = `${visibleText(visible ?? issueBody)}\n\n${budgetLine()}\n${marker}`;
  await request('PATCH', `repos/${repo}/issues/${issue}`, { body: issueBody });
}

async function workflowRuns(file) {
  const runs = [];
  for (let page = 1; page < 20; page++) {
    const data = await api(`repos/${repo}/actions/workflows/${file}/runs?created=%3E%3D${start}&per_page=100&page=${page}`);
    runs.push(...data.workflow_runs);
    if (data.workflow_runs.length < 100) break;
  }
  return runs;
}

function capFromName(name) {
  const match = /cap \$([0-9.]+)/.exec(name ?? '');
  return match ? Number(match[1]) : MAX_AGENT_BUDGET;
}

// The cost of a finished run: 0 when its model step never started (inputs
// refused, setup failed, cancelled while waiting), the logged cost when there
// is one, its cap when the model ran but left no cost (killed, timed out), and
// null while the log cannot be read yet, so it is tried again later.
async function costOf(r) {
  const jobs = (await api(`repos/${repo}/actions/runs/${r.id}/jobs`)).jobs;
  const stepName = r.path?.endsWith('lead.yml') ? 'Run the lead' : 'Run the agent';
  let total = 0;
  for (const job of jobs) {
    const step = job.steps?.find((s) => s.name === stepName);
    if (!step || !step.started_at || step.conclusion === 'skipped') continue;
    let log;
    try {
      log = await logOf(job.id);
    } catch {
      return null;
    }
    total += costIn(log, r.id) ?? capFromName(r.name);
  }
  return total;
}

let reserved = 0;
let activeAgents = [];

async function refreshLedger() {
  const runs = [...(await workflowRuns('agent.yml')), ...(await workflowRuns('lead.yml'))];
  reserved = 0;
  activeAgents = [];
  for (const r of runs) {
    if (String(r.id) === String(runId)) continue;
    if (r.status !== 'completed') {
      reserved += capFromName(r.name);
      if (r.path?.endsWith('agent.yml')) activeAgents.push(r.id);
      continue;
    }
    if (ledger.costs[r.id] !== undefined) continue;
    const cost = await costOf(r);
    // A finished run whose log cannot be read yet stays reserved at its cap.
    if (cost === null) reserved += capFromName(r.name);
    else ledger.costs[r.id] = cost;
  }
}

const spent = () => Object.values(ledger.costs).reduce((sum, value) => sum + value, 0);
const available = () => totalCap - spent() - reserved - cycleCap;

function budgetLine() {
  const s = spent();
  return `**الميزانية:** المصروف ${s.toFixed(2)}$ من ${totalCap}$، والمحجوز للتشغيلات الجارية ${reserved.toFixed(2)}$، والباقي ${(totalCap - s - reserved).toFixed(2)}$ (آخر تحديث: ${new Date().toISOString().slice(0, 16).replace('T', ' ')} UTC).`;
}

// ---- Helpers for the tools -------------------------------------------------

const out = (value) => ({
  content: [{ type: 'text', text: JSON.stringify({ result: value, minutes_left_in_cycle: minutesLeft() }, null, 2) }],
});
const refuse = (why) => ({ content: [{ type: 'text', text: `Refused: ${why}` }], isError: true });

async function jobLogs(id) {
  const jobs = (await api(`repos/${repo}/actions/runs/${id}/jobs`)).jobs;
  const logs = [];
  for (const job of jobs) {
    try {
      logs.push(await logOf(job.id));
    } catch {
      // A log that is not ready yet reads as empty.
    }
  }
  return logs.join('\n');
}

function reportOf(log) {
  const begin = log.lastIndexOf("===== Agent's report =====");
  const end = log.lastIndexOf('===== End of the report =====');
  if (begin < 0 || end < begin) return null;
  return log
    .slice(begin, end)
    .split('\n')
    .slice(1)
    .map((line) => line.replace(/^\S+Z /, ''))
    .join('\n');
}

// The verdict is the report's last non-empty line, nothing quoted before it.
function lastVerdict(report) {
  const last = (report ?? '').trim().split('\n').pop() ?? '';
  const all = [...last.matchAll(VERDICT_RE)];
  return all.length ? all[all.length - 1][1] : null;
}

function keepEnds(text, limit) {
  if (!text || text.length <= limit) return text;
  const half = Math.floor(limit / 2);
  return `${text.slice(0, half)}\n…\n${text.slice(-half)}`;
}

async function runSummary(id) {
  const r = await api(`repos/${repo}/actions/runs/${id}`);
  return { id: r.id, name: r.name, status: r.status, conclusion: r.conclusion, created_at: r.created_at, url: r.html_url };
}

async function samePullRequest(number) {
  const p = await api(`repos/${repo}/pulls/${number}`);
  if (p.head.repo?.full_name !== repo) return { p, error: 'the pull request comes from a fork; the lead does not read or merge forks' };
  return { p };
}

async function checkPassed(sha) {
  const runs = (await api(`repos/${repo}/commits/${sha}/check-runs?check_name=${encodeURIComponent(CI_CHECK)}`)).check_runs;
  const relevant = runs.filter((c) => c.conclusion !== 'skipped' && c.conclusion !== 'cancelled');
  if (relevant.some((c) => c.status !== 'completed')) return { ok: false, why: 'CI is still running' };
  if (relevant.some((c) => c.conclusion === 'success')) return { ok: true };
  return { ok: false, why: relevant.length ? 'CI failed' : 'no CI run' };
}

// A review counts for a pull request when it is an agent.yml run of the named
// agent on its head branch, or on agent/review-pr-<n> started from it, created
// after the head commit, successful, and ending with the expected verdict.
async function reviewHolds(p, reviewRunId, agent, verdict, headDate) {
  const r = await api(`repos/${repo}/actions/runs/${reviewRunId}`);
  const names = [`agent ${agent} on ${p.head.ref} cap `, `agent ${agent} on agent/review-pr-${p.number} cap `];
  if (!r.path?.endsWith('agent.yml') || !names.some((n) => r.name?.startsWith(n))) return `run ${reviewRunId} is not a ${agent} run on this pull request`;
  if (r.conclusion !== 'success') return `the ${agent} run did not succeed`;
  if (new Date(r.created_at) < headDate) return `the ${agent} run started before the head commit; review the current head`;
  const found = lastVerdict(reportOf(await jobLogs(reviewRunId)));
  if (found !== verdict) return `the ${agent} report's last verdict is ${found ?? 'missing'}, not "VERDICT: ${verdict}"`;
  return null;
}

const agentEnum = z.enum(['none', 'ui-builder', 'data-builder', 'audio-builder', 'content-engineer', 'test-engineer', 'code-reviewer', 'identity-auditor']);

// ---- Tools --------------------------------------------------------------

const tools = [
  tool('ledger', 'The spending ledger: spent, reserved by running runs, what one new agent run may still be given, and the active agent runs.', {}, async () => {
    await refreshLedger();
    return out({
      total_cap_usd: totalCap,
      spent_usd: Number(spent().toFixed(2)),
      reserved_usd: reserved,
      this_cycle_cap_usd: cycleCap,
      available_for_new_runs_usd: Number(available().toFixed(2)),
      active_agent_runs: activeAgents,
    });
  }),

  tool(
    'dispatch_agent',
    'Start one run of agent.yml. Returns its run id. Refused past the ledger or past four parallel agent runs. To review a pull request whose branch is not agent/*, use branch agent/review-pr-<number> with base set to its head branch.',
    {
      task: z.string().min(40).describe('The whole, self-contained task text'),
      branch: z.string().regex(/^agent\/[A-Za-z0-9._/-]+$/),
      base: z.string().regex(/^[A-Za-z0-9._/-]+$/).default('main'),
      agent: agentEnum,
      model: z.enum(['claude-opus-5-5', 'claude-sonnet-5-5', 'claude-fable-5-1']),
      effort: z.enum(['low', 'medium', 'high', 'xhigh', 'max']),
      budget_usd: z.number().positive().max(MAX_AGENT_BUDGET),
    },
    async (a) => {
      await refreshLedger();
      if (a.branch.includes('..') || a.base.includes('..')) return refuse('a branch name contains ..');
      if (activeAgents.length >= MAX_PARALLEL_AGENTS) return refuse(`${activeAgents.length} agent runs are active; wait for one`);
      if (a.budget_usd > available()) return refuse(`only ${available().toFixed(2)} USD may be given to a new run`);
      const since = new Date(Date.now() - 10_000).toISOString();
      await dispatch('agent.yml', 'main', {
        task: a.task, branch: a.branch, base: a.base, key: '1',
        budget_usd: String(a.budget_usd), agent: a.agent, model: a.model, effort: a.effort,
      });
      for (let i = 0; i < 20; i++) {
        await sleep(6_000);
        const data = await api(`repos/${repo}/actions/workflows/agent.yml/runs?created=%3E%3D${since}&per_page=20`);
        const found = data.workflow_runs.find((r) => r.name?.includes(` on ${a.branch} cap `));
        if (found) return out({ run_id: found.id, url: found.html_url });
      }
      return out({ run_id: null, note: 'Dispatched, but the run did not appear within two minutes; check list_runs.' });
    },
  ),

  tool(
    'wait',
    'Block until one of the given runs completes, or the minutes pass. Spends no tokens while waiting. Use instead of sleeping in Bash.',
    { run_ids: z.array(z.number()).min(1), minutes: z.number().min(1).max(180) },
    async ({ run_ids, minutes }) => {
      const until = Math.min(Date.now() + minutes * 60_000, deadline - 15 * 60_000);
      let summaries = [];
      do {
        summaries = await Promise.all(run_ids.map(runSummary));
        if (summaries.some((s) => s.status === 'completed')) break;
        await sleep(60_000);
      } while (Date.now() < until);
      return out(summaries);
    },
  ),

  tool(
    'run_report',
    "A finished run's status, cost, the agent's whole report and its last verdict line, or its last error lines.",
    { run_id: z.number() },
    async ({ run_id }) => {
      const summary = await runSummary(run_id);
      const log = await jobLogs(run_id);
      const report = reportOf(log);
      const errors = log.split('\n').filter((line) => line.includes('##[error]')).map((line) => line.slice(0, 400));
      return out({ ...summary, cost_usd: costIn(log, run_id), verdict: lastVerdict(report), report: keepEnds(report, 40_000), errors: errors.slice(-15) });
    },
  ),

  tool(
    'list_runs',
    'Recent runs of one workflow.',
    { workflow: z.enum(['agent.yml', 'ci.yml', 'lead.yml', 'release.yml']), limit: z.number().min(1).max(50).default(20) },
    async ({ workflow, limit }) => {
      const data = await api(`repos/${repo}/actions/workflows/${workflow}/runs?per_page=${limit}`);
      return out(data.workflow_runs.map((r) => ({ id: r.id, name: r.name, branch: r.head_branch, status: r.status, conclusion: r.conclusion, created_at: r.created_at })));
    },
  ),

  tool('list_prs', "Open pull requests from this repository's own branches (forks are left out).", {}, async () => {
    const data = await api(`repos/${repo}/pulls?state=open&per_page=100`);
    return out(
      data
        .filter((p) => p.head.repo?.full_name === repo)
        .map((p) => ({ number: p.number, title: p.title, head: p.head.ref, base: p.base.ref, draft: p.draft, updated_at: p.updated_at })),
    );
  }),

  tool(
    'pr_view',
    'One pull request: body, head commit, how far it is behind main, CI checks on the head, changed files, and the latest comments by the owner and the workflows.',
    { number: z.number() },
    async ({ number }) => {
      const { p, error } = await samePullRequest(number);
      if (error) return refuse(error);
      const checks = await api(`repos/${repo}/commits/${p.head.sha}/check-runs?per_page=100`);
      const files = await allPages(`repos/${repo}/pulls/${number}/files`);
      const comments = await allPages(`repos/${repo}/issues/${number}/comments`);
      const compare = await api(`repos/${repo}/compare/${p.base.ref}...${p.head.sha}`);
      return out({
        number,
        title: p.title,
        draft: p.draft,
        head: p.head.ref,
        head_sha: p.head.sha,
        base: p.base.ref,
        behind_base_by: compare.behind_by,
        mergeable: p.mergeable,
        body: (p.body ?? '').slice(0, 8_000),
        checks: checks.check_runs.map((c) => ({ name: c.name, status: c.status, conclusion: c.conclusion })),
        files: files.map((f) => `${f.status} ${f.filename}`),
        latest_comments: comments
          .filter((c) => c.user.login === owner || c.user.login === TRUSTED_BOT)
          .slice(-8)
          .map((c) => ({ by: c.user.login, at: c.created_at, body: c.body.slice(0, 4_000) })),
      });
    },
  ),

  tool('pr_comment', 'Comment on a pull request.', { number: z.number(), body: z.string().min(1) }, async ({ number, body }) => {
    await comment(number, body);
    return out({ ok: true });
  }),

  tool(
    'merge_pr',
    'Merge a pull request into main with a merge commit, delete its branch and start CI on main. Refused unless: it is from this repository; its branch contains main (not behind), so CI on its head is CI on the merged result; CI passed on its current head; and, except for lead/records-* pull requests that touch only docs/ and HANDOFF.md, a code-reviewer run ending "VERDICT: READY" started after the head commit, plus an identity-auditor run ending "VERDICT: CONFORMS" when lib/ui changes (D-136).',
    { number: z.number(), review_run_id: z.number().optional(), identity_audit_run_id: z.number().optional() },
    async ({ number, review_run_id, identity_audit_run_id }) => {
      const { p, error } = await samePullRequest(number);
      if (error) return refuse(error);
      if (p.state !== 'open') return refuse('the pull request is not open');
      if (p.base.ref !== 'main') return refuse('only pull requests into main are merged here');
      const sha = p.head.sha;
      const head = await checkPassed(sha);
      if (!head.ok) return refuse(`${head.why} on the head ${sha.slice(0, 7)}`);
      const files = (await allPages(`repos/${repo}/pulls/${number}/files`)).map((f) => f.filename);
      const recordsOnly = /^lead\/records-\d+$/.test(p.head.ref) && files.every((f) => f.startsWith('docs/') || f === 'HANDOFF.md');
      if (!recordsOnly) {
        // CI on a head that contains main is CI on the merged result.
        const compare = await api(`repos/${repo}/compare/main...${sha}`);
        if (compare.behind_by > 0) return refuse(`the branch is ${compare.behind_by} commits behind main; have an agent merge main into it, then CI and review again`);
        const headDate = new Date((await api(`repos/${repo}/commits/${sha}`)).commit.committer.date);
        if (!review_run_id) return refuse('give review_run_id: a code-reviewer run on this pull request after its last commit');
        const review = await reviewHolds(p, review_run_id, 'code-reviewer', 'READY', headDate);
        if (review) return refuse(review);
        if (files.some((f) => f.startsWith('lib/ui/'))) {
          if (!identity_audit_run_id) return refuse('lib/ui changes: give identity_audit_run_id, an identity-auditor run after the head commit');
          const audit = await reviewHolds(p, identity_audit_run_id, 'identity-auditor', 'CONFORMS', headDate);
          if (audit) return refuse(audit);
        }
      }
      if (p.draft) {
        const ready = await request('POST', 'graphql', {
          query: 'mutation($id: ID!) { markPullRequestReadyForReview(input: { pullRequestId: $id }) { clientMutationId } }',
          variables: { id: p.node_id },
        });
        if (ready?.errors) return refuse(`could not mark the draft ready: ${JSON.stringify(ready.errors).slice(0, 300)}`);
      }
      await request('PUT', `repos/${repo}/pulls/${number}/merge`, { merge_method: 'merge', sha });
      if (/^(agent|lead|claude)\//.test(p.head.ref)) {
        try {
          await request('DELETE', `repos/${repo}/git/refs/heads/${p.head.ref}`);
        } catch {
          // A branch another open pull request still uses is kept.
        }
      }
      // Merges by the workflow token start no push run, so main is checked here.
      await dispatch('ci.yml', 'main', { task: 'check' });
      return out({ merged: true, sha, note: 'CI started on main; read it with list_runs before relying on main.' });
    },
  ),

  tool('close_pr', 'Close a pull request without merging, with a comment saying why.', { number: z.number(), comment: z.string().min(1) }, async ({ number, comment: why }) => {
    await comment(number, why);
    await request('PATCH', `repos/${repo}/pulls/${number}`, { state: 'closed' });
    return out({ closed: true });
  }),

  tool(
    'dispatch_ci',
    'Start ci.yml on a branch: check, goldens (commits golden images to the branch; look at every changed image before accepting) or apk.',
    { branch: z.string().regex(/^[A-Za-z0-9._/-]+$/), task: z.enum(['check', 'goldens', 'apk']), scope: z.string().default('') },
    async ({ branch, task, scope }) => {
      await dispatch('ci.yml', branch, scope ? { task, scope } : { task });
      return out({ started: true });
    },
  ),

  tool(
    'dispatch_release',
    "Start release.yml on main: runs tools/release/<script> without secrets, signs the files it lists in to-sign.txt with the pack-signing key, and publishes everything to the GitHub Release <tag>. Only main's reviewed code is built and signed.",
    {
      tag: z.string().regex(/^[A-Za-z0-9._-]+$/),
      script: z.string().regex(/^[a-z0-9_-]+\.sh$/),
      title: z.string().default(''),
      prerelease: z.boolean().default(true),
    },
    async (a) => {
      await dispatch('release.yml', 'main', { tag: a.tag, script: a.script, title: a.title || a.tag, prerelease: String(a.prerelease) });
      return out({ started: true });
    },
  ),

  tool(
    'update_status',
    'Replace the visible text of the Arabic tracking issue for the owner. The budget line is added for you.',
    { markdown: z.string().min(20) },
    async ({ markdown }) => {
      await refreshLedger();
      await saveIssue(markdown);
      return out({ ok: true });
    },
  ),

  tool(
    'finish',
    'Stop the lead for good: the work is done, or nothing more can be done. Later cycles will not start until the owner resumes it.',
    { reason_ar: z.string().min(10) },
    async ({ reason_ar }) => {
      ledger.stopped = true;
      ledger.stopReason = reason_ar;
      await saveIssue();
      return out({ stopped: true });
    },
  ),
];

// ---- The cycle ----------------------------------------------------------

function rules() {
  return `You are the autonomous lead of this repository, running unattended in GitHub Actions: one cycle of at most ${cycleMinutes} minutes and ${cycleCap.toFixed(2)} USD. Another cycle starts after you, with no memory but the repository, the pull requests, the run logs and the tracking issue #${issue}.

Read first: CLAUDE.md, docs/PROJECT_STATUS.md, HANDOFF.md (sections 1, 2 and 7), docs/DECISIONS.md (D-136, D-159, D-202, D-203, D-224 and the open decisions), docs/IMPLEMENTATION_PLAN.md, and the tracking issue's text given below. D-203 overrides every older rule that asks the owner or caps a session's spending. GitHub is reached only through the lead tools (mcp__lead__*); git and gh in Bash have no token. Stay on the checked-out branch: read other branches with git fetch, git show and git diff, never git checkout or switch.

Your role (D-159, widened by the owner's delegation D-203):
1. You manage; you write no application code and fix no test yourself. Work is done by runs of agent.yml (dispatch_agent), one task each, on agent/* branches, with the agent and model each task needs. Write each task text so it stands alone, as HANDOFF.md section 2 says.
2. Nobody can answer you. A decision CLAUDE.md gives to the owner is delegated by D-203 to an expert decision: an agent.yml run with agent none, model claude-opus-5-5 at effort xhigh (claude-fable-5-1 only for a question that needs it), read-only, whose task is to decide the question with the reasons, from the repository's documents, and to answer in the form of a DECISIONS.md row. You record its decision. The limits that stay (D-203): Quran text is never typed, edited or generated; no religious or linguistic content is written by a model; content comes only from the sources the owner approved; nothing is uploaded to an app store.
3. Merging (merge_pr) needs a branch that contains main (not behind it), green CI on its current head, and an independent code-reviewer run started after the head commit whose task ends with: "End your report with one line, exactly VERDICT: READY or VERDICT: NOT READY". A change under lib/ui also needs an identity-auditor run whose task ends with: "End your report with one line, exactly VERDICT: CONFORMS or VERDICT: DOES NOT CONFORM". A pull request whose branch is not agent/* is reviewed on branch agent/review-pr-<number> with base set to its head branch. Every review task says to compare against origin/main (git diff origin/main...HEAD). A branch behind main gets main merged in by an agent before its final review. Branches opened before D-203 (#113, #115, #119, #120, #126, #127, #128) cannot take a merge of main from the workflow token, because main's .github/workflows changed and GitHub refuses such a push: have an agent start a new agent/* branch from main, apply the old branch's own changes without its golden images (git diff origin/main...origin/<old branch> -- . ':(exclude)*.png', which never touches .github/), have the images remade with dispatch_ci task goldens, and then close the old pull request pointing to the new one. Golden images come only from dispatch_ci task goldens.
4. Money: the ledger tool is the only measure. Never start a run the ledger refuses. Caps per run as HANDOFF.md section 2 says unless a task clearly needs more (at most 50). At most four agent runs at once, owning different files.
5. Records: you may edit only docs/ and HANDOFF.md, and commit them (Conventional Commits, English) on the current branch; they are pushed as a lead/records-* pull request after this cycle. Merge the previous cycle's records pull request first when its CI is green. Keep docs/PROJECT_STATUS.md true. Take decision numbers after the highest on main and every open pull request.
6. Tell the owner in Arabic, in the tracking issue (update_status): what was done, what runs, decisions taken on his behalf, APKs to try, and what failed. Update it after each important step and before the cycle ends.
7. Order of work, unless the documents show a better one: finish the open pull requests; the partial Phase 1 tasks; the KFGQPC text path and packs, the Zaydi-library tafsir packs and the four recitations (D-203 settles their permissions and reviews); release builds through dispatch_release from main (tools/release/README.md: packs and an APK in a GitHub Release, with an Arabic check list for the owner's phone); then the next phases of the PRD.
8. Use the wait tool to wait for runs; never sleep in Bash. Run commands in the foreground. Never print environment variables or secrets.
9. When fewer than 20 minutes remain, or the cycle's money is nearly spent, stop starting work: commit the records, update the issue, and end with a short English summary. Call finish only when the whole PRD is built or nothing more can be done; otherwise the next cycle continues.`;
}

// Builds this cycle's records on the newest unmerged records branch, so that
// consecutive records pull requests do not conflict.
async function stackOnPreviousRecords() {
  const open = await api(`repos/${repo}/pulls?state=open&per_page=100`);
  const previous = open
    .filter((p) => p.head.repo?.full_name === repo && /^lead\/records-\d+$/.test(p.head.ref))
    .sort((a, b) => b.number - a.number)[0];
  if (!previous) return;
  try {
    await run('git', ['fetch', 'origin', previous.head.ref]);
    await run('git', ['reset', '--hard', 'FETCH_HEAD']);
    await run('git', ['merge', '--no-edit', 'origin/main']);
    console.log(`lead: records continue from ${previous.head.ref} (#${previous.number})`);
  } catch (error) {
    console.log(`lead: records start from main; ${previous.head.ref} could not be taken: ${error?.message ?? error}`);
    await run('git', ['merge', '--abort']).catch(() => {});
    await run('git', ['reset', '--hard', 'origin/main']);
  }
}

let startSha = '';

// Once per cap: the owner raises it each time it runs out (D-224).
async function tellOwnerBudgetIsOut() {
  if (ledger.budgetOutAt === totalCap) return;
  await comment(issue, `@${owner} نفدت ميزانية الوكيل: صُرف ${spent().toFixed(2)}$ من ${totalCap}$، وتوقف العمل حتى تُرفع الميزانية.`);
  ledger.budgetOutAt = totalCap;
  await saveIssue();
}

async function cycle() {
  await loadLedger();
  if (resume && ledger.stopped) {
    ledger.stopped = false;
    ledger.stopReason = '';
  }
  await refreshLedger();
  await saveIssue();
  if (ledger.stopped) {
    console.log(`lead: stopped (${ledger.stopReason}); start the workflow with resume to continue`);
    return { cost: 0, again: false };
  }
  const left = totalCap - spent() - reserved;
  if (left < MIN_TO_CONTINUE * 2) {
    console.log(`lead: not enough budget for a cycle (spent ${spent().toFixed(2)}, reserved ${reserved})`);
    await tellOwnerBudgetIsOut();
    return { cost: 0, again: false };
  }
  // Near the end the lead's own cap shrinks, so most of what is left goes to agents.
  cycleCap = Math.min(defaultCycleCap, Math.max(MIN_TO_CONTINUE, left * 0.25));

  await stackOnPreviousRecords();
  startSha = (await run('git', ['rev-parse', 'HEAD'])).stdout.trim();

  const prompt = `${rules()}\n\n## The tracking issue as it stands\n\n${visibleText(issueBody)}\n\n## Ledger now\n\nSpent ${spent().toFixed(2)} of ${totalCap} USD; reserved by running runs ${reserved}; this cycle's cap ${cycleCap.toFixed(2)}.\n\nBegin.`;
  const abort = new AbortController();
  let timedOut = false;
  const timer = setTimeout(() => {
    timedOut = true;
    abort.abort();
  }, Math.max(0, deadline - Date.now()));
  let result;
  try {
    for await (const message of query({
      prompt,
      options: {
        cwd: env.GITHUB_WORKSPACE ?? process.cwd(),
        settingSources: ['project'],
        systemPrompt: { type: 'preset', preset: 'claude_code' },
        model,
        effort,
        maxBudgetUsd: cycleCap,
        maxTurns: 1000,
        permissionMode: 'bypassPermissions',
        allowDangerouslySkipPermissions: true,
        disallowedTools: ['AskUserQuestion', 'WebFetch', 'WebSearch'],
        strictMcpConfig: true,
        mcpServers: { lead: createSdkMcpServer({ name: 'lead', version: '1.0.0', tools }) },
        abortController: abort,
        env: { ...env, CLAUDE_AGENT_SDK_CLIENT_APP: 'holy-quran-lead-workflow/1' },
        stderr: (data) => process.stderr.write(data),
      },
    })) {
      if (message.type === 'assistant') {
        for (const block of message.message?.content ?? []) {
          if (block.type === 'text' && block.text.trim()) console.log(block.text.slice(0, 2000).replaceAll(COST_MARKER, '#cost#'));
          if (block.type === 'tool_use') console.log(`→ ${block.name} ${JSON.stringify(block.input).slice(0, 300)}`);
        }
      } else if (message.type === 'result') {
        result = message;
      }
    }
  } catch (error) {
    console.error(`lead: the session stopped: ${error?.message ?? error}`);
  } finally {
    clearTimeout(timer);
  }
  const cost = typeof result?.total_cost_usd === 'number' ? result.total_cost_usd : cycleCap;
  console.log(`result: ${result?.subtype ?? 'no_result'}, estimated cost $${cost.toFixed(2)}`);
  console.log(`${COST_MARKER} ${cost}`);
  if (result?.result) console.log(`===== Agent's report =====\n${String(result.result).slice(0, 40_000)}\n===== End of the report =====`);
  // A cycle that failed at once (a refused key, no credit) does not start
  // another; the schedule tries again later.
  const normalEnd = result && (!result.is_error || ['error_max_budget_usd', 'error_max_turns'].includes(result.subtype));
  const worked = Date.now() - startedAt > 10 * 60_000;
  return { cost, again: (timedOut || normalEnd) && worked };
}

async function pushRecords() {
  const head = (await run('git', ['rev-parse', 'HEAD'])).stdout.trim();
  if (!startSha || head === startSha) return;
  const base = (await run('git', ['merge-base', 'origin/main', 'HEAD'])).stdout.trim();
  const changed = (await run('git', ['diff', '--name-only', base, 'HEAD'])).stdout.trim().split('\n').filter(Boolean);
  const bad = changed.filter((f) => !(f.startsWith('docs/') || f === 'HANDOFF.md'));
  if (bad.length) {
    console.log(`::error::The lead's records touch files outside docs/ and HANDOFF.md; not pushed: ${bad.join(', ')}`);
    return;
  }
  const branch = `lead/records-${runId}`;
  await run('git', ['push', `https://x-access-token:${token}@github.com/${repo}.git`, `HEAD:refs/heads/${branch}`]);
  await request('POST', `repos/${repo}/pulls`, {
    base: 'main',
    head: branch,
    title: `docs(records): the lead's records of run ${runId}`,
    body: `Records committed by the lead's cycle (run ${runId}), on top of any earlier unmerged records; merged by a later cycle on green CI (D-203).`,
  });
  await dispatch('ci.yml', branch, { task: 'check' });
}

const outcome = await cycle();
// The cycle's cost goes into the ledger at once, so the next cycle needs no log.
ledger.costs[runId] = outcome.cost;
try {
  await pushRecords();
} catch (error) {
  console.log(`::error::The lead's records were not pushed: ${error?.message ?? error}`);
}
await refreshLedger();
await saveIssue();
const again = outcome.again && !ledger.stopped && totalCap - spent() - reserved >= MIN_TO_CONTINUE * 2;
if (again) {
  await dispatch('lead.yml', 'main', { model, effort, cycle_cap_usd: String(defaultCycleCap) });
  console.log('lead: next cycle started');
} else {
  console.log('lead: no further cycle');
}
if (env.GITHUB_STEP_SUMMARY) {
  appendFileSync(env.GITHUB_STEP_SUMMARY, `## Lead cycle\n\nCost $${outcome.cost.toFixed(2)}; spent $${spent().toFixed(2)} of $${totalCap}; next cycle: ${again}\n`);
}
