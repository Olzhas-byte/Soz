// Asks a running llama-server to split every phrase into tasks and scores the answers.
// Usage: node run.mjs <label> <en|ru|source> <server pid>
// PROMPT: another prompt file to try. APPLY: the built apply/main.swift, to score what the app would show.
// "source": the model quotes the words each task comes from and plain code finds the time in them.
import { readFileSync, writeFileSync } from "node:fs";
import { execFileSync } from "node:child_process";
import { cases } from "./cases.mjs";
import { findTime } from "./time.mjs";

const [label, language, pid] = process.argv.slice(2);
const lists = ["work", "personal", "home", "shopping", "health", "finance", "study", "other"];

const prompt = JSON.parse(readFileSync(process.env.PROMPT ?? new URL("../../Sources/Tasks/TaskPrompt.json", import.meta.url), "utf8"));
const bySource = language === "source";
const instructions = {
  source: prompt.ru.system,
  en: `You turn a dictated voice note into a to-do list. The note is in Russian, Kazakh or a mix of both.
Rules:
- Return only things the speaker still has to do. Thoughts, stories, finished things and cancelled plans are not tasks. If there is nothing to do, return an empty list.
- Every separate action is its own task. Things to buy in one trip are one task.
- title: short, in the language of the note, in the speaker's own words, without the time words. Never translate.
- when: the time words exactly as spoken, or an empty string if none were said for this task. If the speaker corrects themselves, keep only the final version.
- list: the best fitting list.`,
  ru: `Ты превращаешь надиктованную заметку в список задач. Заметка на русском, казахском или на смеси этих языков.
Правила:
- Возвращай только то, что человеку ещё предстоит сделать. Мысли, рассказы, уже сделанное и отменённые планы — не задачи. Если делать нечего, верни пустой список.
- Каждое отдельное действие — отдельная задача. Покупки за один поход — одна задача.
- title: коротко, на языке заметки, словами самого человека, без слов о времени. Ничего не переводи.
- when: слова о времени точно как сказано, или пустая строка, если для этой задачи время не названо. Если человек поправил себя, оставь только последний вариант.
- list: самый подходящий список.`,
};
let examples = [
  ["Утром полил огород. В среду в 7 вечера забрать Сашу с тренировки и ещё лампочки купить.",
    { tasks: [{ title: "Забрать Сашу с тренировки", when: "в среду в 7 вечера", list: "personal" }, { title: "Купить лампочки", when: "", list: "shopping" }] }],
  ["Какой же вчера был длинный день.", { tasks: [] }],
];
const fields = bySource ? ["source", "title", "list"] : ["title", "when", "list"];
const schema = {
  type: "object", required: ["tasks"], additionalProperties: false,
  properties: { tasks: { type: "array", maxItems: 12, items: {
    type: "object", required: fields, additionalProperties: false,
    properties: Object.fromEntries(fields.map((field) => [field, field === "list" ? { type: "string", enum: lists } : { type: "string" }])) } } },
};

// The same choice as TaskRules.language in the app.
function promptFor(text) {
  if (/[әғқңөұүһі]/iu.test(text)) return prompt.kk;
  return (text.match(/[a-z]/gi) ?? []).length > (text.match(/[а-я]/gi) ?? []).length ? prompt.en : prompt.ru;
}

async function ask(text) {
  const messages = [{ role: "system", content: bySource ? promptFor(text).system : instructions[language] }];
  if (bySource) examples = promptFor(text).examples.map((example) => [example.note, JSON.parse(example.answer)]);
  for (const [question, answer] of examples) {
    messages.push({ role: "user", content: question }, { role: "assistant", content: JSON.stringify(answer) });
  }
  messages.push({ role: "user", content: text });
  const response = await fetch("http://127.0.0.1:8080/v1/chat/completions", {
    method: "POST", headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ messages, temperature: 0, max_tokens: 500, chat_template_kwargs: { enable_thinking: false },
      response_format: { type: "json_schema", json_schema: { name: "tasks", strict: true, schema } } }),
  });
  if (!response.ok) throw new Error(`${response.status} ${await response.text()}`);
  return response.json();
}

function score(expected, got) {
  const left = [...got];
  const errors = [];
  let lists = 0;
  for (const task of expected) {
    const index = left.findIndex((item) => task.t.test(item.title.toLowerCase()));
    if (index < 0) { errors.push(`missed ${task.t}`); continue; }
    const [item] = left.splice(index, 1);
    if (task.n?.test(item.title.toLowerCase())) errors.push(`invented "${item.title}"`);
    const when = item.when.trim().toLowerCase();
    if (task.w === null && when) errors.push(`invented time "${item.when}"`);
    if (task.w && !task.w.test(when)) errors.push(`wrong time "${item.when}" for ${task.t}`);
    if (task.c.includes(item.list)) lists += 1; else errors.push(`list ${item.list} for ${task.t}`);
  }
  for (const item of left) errors.push(`extra "${item.title}"`);
  return { errors, lists, hard: errors.filter((error) => !error.startsWith("list ")).length };
}

const results = [];
for (const item of cases) {
  const started = Date.now();
  let got = [], raw = "", failure = null, usage = {}, timings = {};
  try {
    const answer = await ask(item.text);
    raw = answer.choices[0].message.content;
    usage = answer.usage; timings = answer.timings ?? {};
    got = JSON.parse(raw).tasks;
    if (process.env.APPLY) got = JSON.parse(execFileSync(process.env.APPLY, { input: JSON.stringify({ note: item.text, answer: raw }) + "\n" }));
    else if (bySource) for (const task of got) task.when = findTime(task.source);
  } catch (error) { failure = String(error).slice(0, 300); }
  const result = score(item.tasks, got);
  if (failure) { result.errors.push(failure); result.hard += 1; }
  results.push({ id: item.id, text: item.text, got, seconds: (Date.now() - started) / 1000, tokens: usage.completion_tokens, speed: timings.predicted_per_second, expected: item.tasks.length, ...result, failure, raw });
  if (/^(errand|last)/.test(item.id)) console.log("     model: " + raw);
  console.log(`${result.hard ? "FAIL" : result.errors.length ? "list" : "ok  "} ${item.id} ${got.map((t) => `[${t.title} | ${t.when} | ${t.list}]`).join(" ")} ${result.errors.length ? "=> " + result.errors.join("; ") : ""}`);
}
const memory = Number(/VmHWM:\s+(\d+)/.exec(readFileSync(`/proc/${pid}/status`, "utf8"))[1]) / 1000;
const group = (prefix) => results.filter((r) => prefix.test(r.id));
const passed = (items) => `${items.filter((r) => !r.hard).length}/${items.length}`;
const ru = group(/^ru/);
const summary = { label, language, ru: passed(ru), fresh: passed(group(/^new/)), found: `${results.filter((r) => /^(ru|new)/.test(r.id) && !r.errors.some((e) => /^(missed|extra)/.test(e))).length}/${group(/^(ru|new)/).length}`, other: passed(group(/^(mix|kk)/)), english: passed(group(/^en\d/)), errands: passed(group(/^errand/)), last: passed(group(/^last/)),
  lists: `${ru.reduce((n, r) => n + r.lists, 0)}/${ru.reduce((n, r) => n + r.expected, 0)}`,
  secondsPerPhrase: +(results.reduce((n, r) => n + r.seconds, 0) / results.length).toFixed(1), memoryMB: Math.round(memory) };
console.log("SUMMARY " + JSON.stringify(summary));
writeFileSync(`result-${label}-${language}${process.env.NAME ? "-" + process.env.NAME : ""}.json`, JSON.stringify({ summary, results }, null, 1));
