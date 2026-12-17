#!/usr/bin/env node
/**
 * Prepara una copia local de Wikcionario español para Papa Caliente.
 *
 * Uso:
 *   node scripts/preparar-wikcionario-es.mjs entrada-wikcionario.jsonl salida-kingo.jsonl
 *
 * Entrada: JSONL de Wiktextract/Wikcionario con lang_code=es, word,
 * categories y opcionalmente senses[].categories y forms[].
 * Salida: una fila por palabra con etiquetas temáticas textuales.
 *
 * Conserva la atribución y licencia del conjunto original. El usuario debe
 * revisar y conservar también el archivo de licencia del dump descargado.
 */
import fs from 'node:fs';
import readline from 'node:readline';

const [input, output] = process.argv.slice(2);
if (!input || !output) {
  console.error('Uso: node scripts/preparar-wikcionario-es.mjs entrada.jsonl salida-kingo.jsonl');
  process.exit(2);
}

const normalize = (value) => String(value ?? '')
  .toLocaleLowerCase('es')
  .normalize('NFD')
  .replace(/[\u0300-\u036f]/g, '')
  .replace(/[^a-zñ0-9]/g, '');

const validWord = (value) => {
  const word = String(value ?? '').trim();
  return word.length >= 2 && word.length <= 50 && /^[\p{L}]+(?:[-'][\p{L}]+)*$/u.test(word);
};

const labelOf = (item) => {
  if (typeof item === 'string') return item.trim();
  if (item && typeof item === 'object') return String(item.name ?? item.category ?? '').trim();
  return '';
};

const collectLabels = (entry) => {
  const labels = new Set();
  for (const item of (Array.isArray(entry.categories) ? entry.categories : [])) {
    const label = labelOf(item);
    if (label) labels.add(label.toLocaleLowerCase('es'));
  }
  for (const sense of (Array.isArray(entry.senses) ? entry.senses : [])) {
    for (const item of (Array.isArray(sense.categories) ? sense.categories : [])) {
      const label = labelOf(item);
      if (label) labels.add(label.toLocaleLowerCase('es'));
    }
  }
  return [...labels];
};

const words = new Map();
const rl = readline.createInterface({ input: fs.createReadStream(input), crlfDelay: Infinity });
let read = 0, accepted = 0;

for await (const line of rl) {
  if (!line.trim()) continue;
  read++;
  let entry;
  try { entry = JSON.parse(line); } catch { continue; }
  const langCode = String(entry.lang_code ?? entry.language_code ?? '').toLowerCase();
  const langName = String(entry.lang ?? entry.language ?? entry.lang_name ?? '').toLowerCase();
  if (langCode && langCode !== 'es' && langName !== 'spanish' && langName !== 'español') continue;
  if (!langCode && !['spanish', 'español'].includes(langName)) continue;

  const labels = collectLabels(entry);
  const candidates = [entry.word];
  for (const form of (Array.isArray(entry.forms) ? entry.forms : [])) {
    const value = typeof form === 'string' ? form : form?.form;
    if (value) candidates.push(value);
  }

  for (const candidate of candidates) {
    if (!validWord(candidate)) continue;
    const key = normalize(candidate);
    if (!key) continue;
    const existing = words.get(key) ?? { palabra: String(candidate).trim().toLocaleLowerCase('es'), etiquetas: new Set() };
    for (const label of labels) existing.etiquetas.add(label);
    words.set(key, existing);
    accepted++;
  }
}

const out = fs.createWriteStream(output, { encoding: 'utf8' });
for (const item of words.values()) {
  out.write(JSON.stringify({ palabra: item.palabra, etiquetas: [...item.etiquetas] }) + '\n');
}
await new Promise((resolve, reject) => { out.end(resolve); out.on('error', reject); });

console.log(JSON.stringify({
  lineasLeidas: read,
  formasProcesadas: accepted,
  palabrasUnicas: words.size,
  archivo: output,
  fuente: 'Wikcionario español / Wiktextract',
  licencia: 'Conservar atribución y avisos CC BY-SA / GFDL del conjunto original'
}, null, 2));
