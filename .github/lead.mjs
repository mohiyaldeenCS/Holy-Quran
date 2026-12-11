// Runs one cycle of the autonomous lead (D-203) inside the `lead` workflow
// (.github/workflows/lead.yml). The model plans, delegates and merges only
// through the tools below; it never holds the GitHub token. The ledger that
// keeps the owner's spending cap is computed here from the run logs, not by
// the model, and is kept in the tracking issue.
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { appendFileSync } from 'node:fs';
import { query, tool, createSdkMcpServer } from '@anthropic-ai/claude-agent-sdk';
import { z } from 'zod';

const run = promisify(execFile);
const env = process.env;
const repo = env.GITHUB_REPOSITORY;
const token = env.LEAD_GH_TOKEN;
const issue = Number(env.LEAD_ISSUE);
const totalCap = Number(env.LEAD_TOTAL_CAP_USD);
const start = env.LEAD_START;
let cycleCap = Number(env.LEAD_CYCLE_CAP_USD);
const model = env.LEAD_MODEL;
const effort = env.LEAD_EFFORT;
const resume = env.LEAD_RESUME === 'true';
const runId = env.GITHUB_RUN_ID;
const startedAt = Date.now();
const cycleMinutes = Number(env.LEAD_CYCLE_MINUTES || 300);
const deadline = startedAt + cycleMinutes * 60_000;

const MAX_AGENT_BUDGET = 50;
const MAX_PARALLEL_AGENTS = 4;
const MIN_TO_CONTINUE = 3;
const CI_CHECK = 'Format, analyze, test';
const LEDGER_RE = /<!-- lead-ledger:([A-Za-z0-9+/=]+) -->/;
const COST_RE = /result: [a-z_]+, estimated cost \$([0-9.]+)/g;

for (const [name, value] of Object.entries({ repo, token, issue, totalCap, start, cycleCap })) {
  if (!value) {
    console.error(`lead: ${name} is not set`);
    process.exit(1);
  }
}

// The model's own environment has no GitHub token.
const modelEnv = { ...env };
delete modelEnv.LEAD_GH_TOKEN;
delete modelEnv.GH_TOKEN;
delete modelEnv.GITHUB_TOKEN;

async function gh(args, { json = true } = {}) {
  const { stdout } = await run('gh', args, {
    env: { ...env, GH_TOKEN: token },
    maxBuffer: 64 * 1024 * 1024,
  });
  return json ? JSON.parse(stdout || 'null') : stdout;
}

const api = (path, extra = []) => gh(['api', path, ...extra]);
const minutesLeft = () => Math.max(0, Math.round((deadline - Date.now()) / 60_000));
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

// ---- Ledger -------------------------------------------------------------

let ledger = { costs: {}, stopped: false, stopReason: '' };
let issueBody = '';

async function loadLedger() {
  const data = await api(`repos/${repo}/issues/${issue}`);
  issueBody = data.body ?? '';
  const match = issueBody.match(LEDGER_RE);
  if (match) ledger = { ...ledger, ...JSON.parse(Buffer.from(match[1], 'base64').toString('utf8')) };
}

function ledgerMarker() {
  return `<!-- lead-ledger:${Buffer.from(JSON.stringify(ledger)).toString('base64')} -->`;
}

async function saveIssue(visible) {
  const text = (visible ?? issueBody.replace(LEDGER_RE, '')).replace(/\n*\*\*الميزانية:\*\*[^\n]*/g, '').trimEnd();
  issueBody = `${text}\n\n${budgetLine()}\n${ledgerMarker()}`;
  await gh(['api', '-X', 'PATCH', `repos/${repo}/issues/${issue}`, '-f', `body=${issueBody}`]);
}

async function workflowRuns(file) {
  const runs = [];
  for (let page = 1; page < 20; page++) {
    const data = await api(
      `repos/${repo}/actions/workflows/${file}/runs?created=%3E%3D${start}&per_page=100&page=${page}`,
    );
    runs.push(...data.workflow_runs);
    if (data.workflow_runs.length < 100) break;
  }
  return runs;
}

function capFromName(name, fallback) {
  const match = /cap \$([0-9.]+)/.exec(name ?? '');
  return match ? Number(match[1]) : fallback;
}

async function costFromLogs(id) {
  const jobs = await api(`repos/${repo}/actions/runs/${id}/jobs`);
  let cost = null;
  for (const job of jobs.jobs) {
    let log = '';
    try {
      log = await gh(['api', `repos/${repo}/actions/jobs/${job.id}/logs`], { json: false });
    } catch {
      continue;
    }
    const matches = [...log.matchAll(COST_RE)];
    if (matches.length) cost = (cost ?? 0) + Number(matches[matches.length - 1][1]);
  }
  return cost;
}

let reserved = 0;
let activeAgents = [];

async function refreshLedger() {
  const agents = await workflowRuns('agent.yml');
  const leads = await workflowRuns('lead.yml');
  reserved = 0;
  activeAgents = [];
  for (const r of [...agents, ...leads]) {
    const isLead = r.path?.endsWith('lead.yml') || r.name?.startsWith('lead');
    const cap = isLead ? cycleCap : capFromName(r.name, MAX_AGENT_BUDGET);
    if (String(r.id) === String(runId)) continue;
    if (r.status !== 'completed') {
      reserved += cap;
      if (!isLead) activeAgents.push(r.id);
      continue;
    }
    if (ledger.costs[r.id] !== undefined) continue;
    const cost = await costFromLogs(r.id);
    // A run that ended without its cost line (cancelled, timed out) is
    // counted at its cap: the console may have charged up to it.
    ledger.costs[r.id] = cost ?? (r.conclusion === 'skipped' ? 0 : cap);
  }
}

const spent = () => Object.values(ledger.costs).reduce((sum, value) => sum + value, 0);
const available = () => totalCap - spent() - reserved - cycleCap;

function budgetLine() {
  const s = spent();
  return `**الميزانية:** المصروف ${s.toFixed(2)}$ من ${totalCap}$، والمحجوز للتشغيلات الجارية ${reserved.toFixed(2)}$، والباقي ${(totalCap - s - reserved).toFixed(2)}$ (آخر تحديث: ${new Date().toISOString().slice(0, 16).replace('T', ' ')} UTC).`;
}

// ---- Tools --------------------------------------------------------------

const text = (value) => ({
  content: [{ type: 'text', text: typeof value === 'string' ? value : JSON.stringify(value, null, 2) }],
});
const refuse = (why) => ({ content: [{ type: 'text', text: `Refused: ${why}` }], isError: true });
const withTime = (value) => text({ ...value, minutes_left_in_cycle: minutesLeft() });

function reportOf(log) {
  const begin = log.lastIndexOf("===== Agent's report =====");
  const end = log.lastIndexOf('===== End of the report =====');
  if (begin < 0 || end < begin) return null;
  return log
    .slice(begin, end)
    .split('\n')
    .slice(1)
    .map((line) => line.replace(/^\S+Z /, ''))
    .join('\n')
    .slice(0, 40_000);
}

async function runSummary(id) {
  const r = await api(`repos/${repo}/actions/runs/${id}`);
  return { id: r.id, name: r.name, status: r.status, conclusion: r.conclusion, created_at: r.created_at, url: r.html_url };
}

const tools = [
  tool('ledger', 'The spending ledger: spent, reserved by running runs, what one new agent run may still be given, and the active agent runs.', {}, async () => {
    await refreshLedger();
    return withTime({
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
    'Start one run of agent.yml on a branch. Returns its run id. Refused past the ledger, past four parallel agent runs, or with an invalid branch.',
    {
      task: z.string().min(40).describe('The whole, self-contained task text'),
      branch: z.string().regex(/^agent\/[A-Za-z0-9._/-]+$/),
      base: z.string().regex(/^[A-Za-z0-9._/-]+$/).default('main'),
      agent: z.enum(['none', 'ui-builder', 'data-builder', 'audio-builder', 'content-engineer', 'test-engineer', 'code-reviewer', 'identity-auditor']),
      model: z.enum(['claude-opus-5-5', 'claude-sonnet-5-5', 'claude-fable-5-1']),
      effort: z.enum(['low', 'medium', 'high', 'xhigh', 'max']),
      budget_usd: z.number().positive().max(MAX_AGENT_BUDGET),
    },
    async (a) => {
      await refreshLedger();
      if (a.branch.includes('..')) return refuse('branch contains ..');
      if (activeAgents.length >= MAX_PARALLEL_AGENTS) return refuse(`${activeAgents.length} agent runs are active; wait for one`);
      if (a.budget_usd > available()) return refuse(`only ${available().toFixed(2)} USD may be given to a new run`);
      const since = new Date(Date.now() - 10_000).toISOString();
      await gh(
        ['workflow', 'run', 'agent.yml', '--repo', repo, '--ref', 'main',
          '-f', `task=${a.task}`, '-f', `branch=${a.branch}`, '-f', `base=${a.base}`, '-f', 'key=1',
          '-f', `budget_usd=${a.budget_usd}`, '-f', `agent=${a.agent}`, '-f', `model=${a.model}`, '-f', `effort=${a.effort}`],
        { json: false },
      );
      for (let i = 0; i < 20; i++) {
        await sleep(6_000);
        const data = await api(`repos/${repo}/actions/workflows/agent.yml/runs?created=%3E%3D${since}&per_page=20`);
        const found = data.workflow_runs.find((r) => r.name?.includes(` on ${a.branch} cap `));
        if (found) return withTime({ run_id: found.id, url: found.html_url });
      }
      return withTime({ run_id: null, note: 'Dispatched, but the run did not appear within two minutes; check list_runs.' });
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
      return withTime({ runs: summaries });
    },
  ),

  tool(
    'run_report',
    "A finished run's status, cost and the agent's whole report (agent and lead runs), or its last error lines.",
    { run_id: z.number() },
    async ({ run_id }) => {
      const summary = await runSummary(run_id);
      const jobs = await api(`repos/${repo}/actions/runs/${run_id}/jobs`);
      let report = null;
      let cost = null;
      const errors = [];
      for (const job of jobs.jobs) {
        let log = '';
        try {
          log = await gh(['api', `repos/${repo}/actions/jobs/${job.id}/logs`], { json: false });
        } catch {
          continue;
        }
        report = reportOf(log) ?? report;
        for (const match of log.matchAll(COST_RE)) cost = Number(match[1]);
        for (const line of log.split('\n')) if (line.includes('##[error]')) errors.push(line.slice(0, 400));
      }
      return withTime({ ...summary, cost_usd: cost, report, errors: errors.slice(-15) });
    },
  ),

  tool(
    'list_runs',
    'Recent runs of one workflow.',
    { workflow: z.enum(['agent.yml', 'ci.yml', 'lead.yml', 'release.yml']), limit: z.number().min(1).max(50).default(20) },
    async ({ workflow, limit }) => {
      const data = await api(`repos/${repo}/actions/workflows/${workflow}/runs?per_page=${limit}`);
      return withTime(
        data.workflow_runs.map((r) => ({ id: r.id, name: r.name, branch: r.head_branch, status: r.status, conclusion: r.conclusion, created_at: r.created_at })),
      );
    },
  ),

  tool('list_prs', 'Open pull requests.', {}, async () => {
    const data = await api(`repos/${repo}/pulls?state=open&per_page=100`);
    return withTime(data.map((p) => ({ number: p.number, title: p.title, head: p.head.ref, base: p.base.ref, draft: p.draft, updated_at: p.updated_at })));
  }),

  tool(
    'pr_view',
    'One pull request: body, head commit, CI checks on the head, changed files and the latest comments.',
    { number: z.number() },
    async ({ number }) => {
      const p = await api(`repos/${repo}/pulls/${number}`);
      const checks = await api(`repos/${repo}/commits/${p.head.sha}/check-runs?per_page=100`);
      const files = await api(`repos/${repo}/pulls/${number}/files?per_page=100`);
      const comments = await api(`repos/${repo}/issues/${number}/comments?per_page=100`);
      return withTime({
        number,
        title: p.title,
        state: p.state,
        draft: p.draft,
        head: p.head.ref,
        head_sha: p.head.sha,
        base: p.base.ref,
        mergeable: p.mergeable,
        mergeable_state: p.mergeable_state,
        body: (p.body ?? '').slice(0, 8_000),
        checks: checks.check_runs.map((c) => ({ name: c.name, status: c.status, conclusion: c.conclusion, completed_at: c.completed_at })),
        files: files.map((f) => `${f.status} ${f.filename}`),
        latest_comments: comments.slice(-8).map((c) => ({ by: c.user.login, at: c.created_at, body: c.body.slice(0, 4_000) })),
      });
    },
  ),

  tool('pr_comment', 'Comment on a pull request.', { number: z.number(), body: z.string().min(1) }, async ({ number, body }) => {
    await gh(['api', '-X', 'POST', `repos/${repo}/issues/${number}/comments`, '-f', `body=${body}`]);
    return withTime({ ok: true });
  }),

  tool(
    'merge_pr',
    'Merge a pull request with a merge commit, then delete its branch. Refused unless CI ("Format, analyze, test") passed on the current head and, for agent branches, a code-reviewer run of agent.yml on that branch succeeded after the head commit (D-136).',
    { number: z.number(), review_run_id: z.number().optional() },
    async ({ number, review_run_id }) => {
      const p = await api(`repos/${repo}/pulls/${number}`);
      if (p.state !== 'open') return refuse('the pull request is not open');
      const sha = p.head.sha;
      const checks = (await api(`repos/${repo}/commits/${sha}/check-runs?check_name=${encodeURIComponent(CI_CHECK)}`)).check_runs;
      const latest = checks.sort((x, y) => String(y.started_at).localeCompare(String(x.started_at)))[0];
      if (!latest || latest.status !== 'completed' || latest.conclusion !== 'success') {
        return refuse(`CI has not passed on the head ${sha.slice(0, 7)} (${latest ? `${latest.status}/${latest.conclusion}` : 'no check run'})`);
      }
      if (!p.head.ref.startsWith('lead/')) {
        if (!review_run_id) return refuse('give review_run_id: a code-reviewer run on this branch after its last commit');
        const r = await api(`repos/${repo}/actions/runs/${review_run_id}`);
        const commit = await api(`repos/${repo}/commits/${sha}`);
        if (!r.path?.endsWith('agent.yml') || !r.name?.startsWith(`agent code-reviewer on ${p.head.ref} cap `)) {
          return refuse('that run is not a code-reviewer run on this branch');
        }
        if (r.conclusion !== 'success') return refuse('that review run did not succeed');
        if (new Date(r.created_at) < new Date(commit.commit.committer.date)) {
          return refuse('that review started before the head commit; review the current head');
        }
      }
      if (p.draft) await gh(['pr', 'ready', String(number), '--repo', repo], { json: false });
      await gh(['api', '-X', 'PUT', `repos/${repo}/pulls/${number}/merge`, '-f', 'merge_method=merge', '-f', `sha=${sha}`]);
      if (p.head.repo?.full_name === repo && /^(agent|lead|claude)\//.test(p.head.ref)) {
        try {
          await gh(['api', '-X', 'DELETE', `repos/${repo}/git/refs/heads/${p.head.ref}`], { json: false });
        } catch {
          // A branch another open pull request still uses is kept.
        }
      }
      return withTime({ merged: true, sha });
    },
  ),

  tool('close_pr', 'Close a pull request without merging, with a comment saying why.', { number: z.number(), comment: z.string().min(1) }, async ({ number, comment }) => {
    await gh(['api', '-X', 'POST', `repos/${repo}/issues/${number}/comments`, '-f', `body=${comment}`]);
    await gh(['api', '-X', 'PATCH', `repos/${repo}/pulls/${number}`, '-f', 'state=closed']);
    return withTime({ closed: true });
  }),

  tool(
    'dispatch_ci',
    'Start ci.yml on a branch: check, goldens (commits golden images to the branch; look at every changed image before accepting) or apk.',
    { branch: z.string().regex(/^[A-Za-z0-9._/-]+$/), task: z.enum(['check', 'goldens', 'apk']), scope: z.string().default('') },
    async ({ branch, task, scope }) => {
      const args = ['workflow', 'run', 'ci.yml', '--repo', repo, '--ref', branch, '-f', `task=${task}`];
      if (scope) args.push('-f', `scope=${scope}`);
      await gh(args, { json: false });
      return withTime({ started: true });
    },
  ),

  tool(
    'dispatch_release',
    'Start release.yml: runs tools/release/<script> from a ref without secrets, signs the files it lists in to-sign.txt with the pack-signing key, and publishes everything to the GitHub Release <tag>.',
    {
      ref: z.string().regex(/^[A-Za-z0-9._/-]+$/),
      tag: z.string().regex(/^[A-Za-z0-9._-]+$/),
      script: z.string().regex(/^[a-z0-9_-]+\.sh$/),
      title: z.string().default(''),
      prerelease: z.boolean().default(true),
    },
    async (a) => {
      await gh(
        ['workflow', 'run', 'release.yml', '--repo', repo, '--ref', 'main', '-f', `ref=${a.ref}`, '-f', `tag=${a.tag}`,
          '-f', `script=${a.script}`, '-f', `title=${a.title || a.tag}`, '-f', `prerelease=${a.prerelease}`],
        { json: false },
      );
      return withTime({ started: true });
    },
  ),

  tool(
    'update_status',
    'Replace the visible text of the Arabic tracking issue for the owner. The budget line is added for you.',
    { markdown: z.string().min(20) },
    async ({ markdown }) => {
      await refreshLedger();
      await saveIssue(markdown.trim());
      return withTime({ ok: true });
    },
  ),

  tool(
    'finish',
    'Stop the lead for good: the work is done, or nothing more can be done without the owner. Later cycles will not start until the owner resumes it.',
    { reason_ar: z.string().min(10) },
    async ({ reason_ar }) => {
      ledger.stopped = true;
      ledger.stopReason = reason_ar;
      await saveIssue();
      return withTime({ stopped: true });
    },
  ),
];

// ---- The cycle ----------------------------------------------------------

const rules = `You are the autonomous lead of this repository, running unattended in GitHub Actions, one cycle of at most ${cycleMinutes} minutes and ${cycleCap} USD. Another cycle starts after you, with no memory but the repository, the pull requests, the run logs and the tracking issue #${issue}.

Read first: CLAUDE.md, docs/PROJECT_STATUS.md, HANDOFF.md (sections 1, 2 and 7), docs/DECISIONS.md (D-136, D-159, D-202, D-203 and the open decisions), docs/IMPLEMENTATION_PLAN.md, and the tracking issue's text given below. GitHub is reached only through the lead tools (mcp__lead__*); git and gh in Bash have no token. Stay on the checked-out branch: read other branches with git fetch, git show and git diff, never git checkout or switch.

Your role (D-159, widened by the owner's delegation D-203):
1. You manage; you write no application code and fix no test yourself. Work is done by runs of agent.yml (dispatch_agent), one task each, on agent/* branches, with the agent and model each task needs. Write each task text so it stands alone, as HANDOFF.md section 2 says.
2. Nobody can answer you. Every decision CLAUDE.md gives to the owner is delegated by D-203 to an expert decision: start an agent.yml run with agent none, model claude-opus-5-5 at effort xhigh (claude-fable-5-1 only for a question that needs it), read-only, whose task is to decide the question with the reasons, from the repository's documents, and to answer in the form of a DECISIONS.md row. You record its decision. The limits that stay (D-203): Quran text is never typed, edited or generated; no religious or linguistic content is written by a model; content comes only from the sources the owner approved; nothing is published to an app store.
3. Merge with merge_pr after an independent code-reviewer run on the current head and green CI (D-136). An identity-auditor run is also needed before merging a change to lib/ui. Golden images come only from dispatch_ci task goldens; look at the changed images' report before accepting.
4. Money: the ledger tool is the only measure. Never start a run the ledger refuses. Caps per run as HANDOFF.md section 2 says unless a task clearly needs more (at most 50). At most four agent runs at once, owning different files.
5. Records: you may edit only docs/ and HANDOFF.md in your checkout, and commit them (Conventional Commits, English) on the current branch; they are pushed as a lead/* pull request after this cycle, which a later cycle merges on green CI. Keep docs/PROJECT_STATUS.md true. Take decision numbers after the highest on main and every open pull request.
6. Tell the owner in Arabic, in the tracking issue (update_status): what was done, what runs, decisions taken on his behalf, APKs to try, and what failed. Update it after each important step and before the cycle ends.
7. Order of work, unless the documents show a better one: finish the open pull requests; the partial Phase 1 tasks; the KFGQPC text path and packs, the Zaydi-library tafsir packs and the four recitations (D-203 settles their permissions and reviews); release builds through dispatch_release (packs and an APK in a GitHub Release, with an Arabic checklist for the owner's phone); then the next phases of the PRD.
8. Use the wait tool to wait for runs; never sleep in Bash. Run commands in the foreground. Never print environment variables or secrets.
9. When fewer than 20 minutes remain, or the cycle's money is nearly spent, stop starting work: commit the records, update the issue, and end with a short English summary. Call finish only when the whole PRD is built or nothing more can be done without the owner; otherwise the next cycle continues.`;

async function main() {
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
    return { cost: 0, again: false };
  }
  // Near the end the lead's own cap shrinks, so most of what is left goes to agents.
  cycleCap = Math.min(cycleCap, Math.max(MIN_TO_CONTINUE, left * 0.25));

  const visibleIssue = issueBody.replace(LEDGER_RE, '').trim();
  const prompt = `${rules}\n\n## The tracking issue as it stands\n\n${visibleIssue}\n\n## Ledger now\n\nSpent ${spent().toFixed(2)} of ${totalCap} USD; reserved by running runs ${reserved}; this cycle's cap ${cycleCap}.\n\nBegin.`;

  const abort = new AbortController();
  const timer = setTimeout(() => abort.abort(), Math.max(0, deadline - Date.now()));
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
        strictMcpConfig: true,
        mcpServers: { lead: createSdkMcpServer({ name: 'lead', version: '1.0.0', tools }) },
        abortController: abort,
        env: { ...modelEnv, CLAUDE_AGENT_SDK_CLIENT_APP: 'holy-quran-lead-workflow/1' },
        stderr: (data) => process.stderr.write(data),
      },
    })) {
      if (message.type === 'assistant') {
        for (const block of message.message?.content ?? []) {
          if (block.type === 'text' && block.text.trim()) console.log(block.text.slice(0, 2000));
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
  if (result?.result) console.log(`===== Agent's report =====\n${String(result.result).slice(0, 40_000)}\n===== End of the report =====`);
  return { cost, again: true };
}

async function pushRecords() {
  const base = (await run('git', ['rev-parse', 'origin/main'])).stdout.trim();
  const changed = (await run('git', ['diff', '--name-only', base, 'HEAD'])).stdout.trim();
  if (!changed) return;
  const bad = changed.split('\n').filter((f) => !(f.startsWith('docs/') || f === 'HANDOFF.md'));
  if (bad.length) {
    console.error(`lead: records commits touch files outside docs/ and HANDOFF.md; not pushed: ${bad.join(', ')}`);
    return;
  }
  const branch = `lead/records-${runId}`;
  await run('git', ['push', `https://x-access-token:${token}@github.com/${repo}.git`, `HEAD:refs/heads/${branch}`]);
  await gh(['pr', 'create', '--repo', repo, '--base', 'main', '--head', branch, '--title', `docs(records): the lead's records of run ${runId}`,
    '--body', `Records committed by the lead's cycle (run ${runId}); merged by a later cycle on green CI (D-203).`], { json: false });
  await gh(['workflow', 'run', 'ci.yml', '--repo', repo, '--ref', branch, '-f', 'task=check'], { json: false });
}

const outcome = await main();
// The cycle's cost goes into the ledger at once, so the next cycle needs no log.
ledger.costs[runId] = outcome.cost;
try {
  await pushRecords();
} catch (error) {
  console.error(`lead: records were not pushed: ${error?.message ?? error}`);
}
await refreshLedger();
await saveIssue();
const again = outcome.again && !ledger.stopped && totalCap - spent() - reserved >= MIN_TO_CONTINUE * 2;
if (again) {
  await gh(['workflow', 'run', 'lead.yml', '--repo', repo, '--ref', 'main'], { json: false });
  console.log('lead: next cycle started');
} else {
  console.log('lead: no further cycle');
}
if (env.GITHUB_STEP_SUMMARY) {
  appendFileSync(env.GITHUB_STEP_SUMMARY, `## Lead cycle\n\nCost $${outcome.cost.toFixed(2)}; spent $${spent().toFixed(2)} of $${totalCap}; next cycle: ${again}\n`);
}
