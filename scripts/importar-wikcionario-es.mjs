#!/usr/bin/env node
/**
 * Importa un JSONL preparado a la caché local de Papa Caliente.
 * Requiere SUPABASE_URL y SUPABASE_SERVICE_ROLE_KEY en el entorno.
 */
import fs from 'node:fs';
import readline from 'node:readline';

const [file, version] = process.argv.slice(2);
const url = process.env.SUPABASE_URL?.replace(/\/$/, '');
const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
if (!file || !version || !url || !key) {
  console.error('Uso: SUPABASE_URL=... SUPABASE_SERVICE_ROLE_KEY=... node scripts/importar-wikcionario-es.mjs archivo.jsonl version');
  process.exit(2);
}

const endpoint = `${url}/rest/v1/rpc/papa_caliente_sync_importar_lexico`;
const send = async (items, final = false) => {
  const response = await fetch(endpoint, {
    method: 'POST',
    headers: {
      apikey: key,
      Authorization: `Bearer ${key}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ p_items: items, p_version: version, p_final: final }),
  });
  const body = await response.text();
  if (!response.ok) throw new Error(`Supabase ${response.status}: ${body.slice(0, 1200)}`);
  return body ? JSON.parse(body) : {};
};

const rl = readline.createInterface({ input: fs.createReadStream(file), crlfDelay: Infinity });
let batch = [], sent = 0, lines = 0;
for await (const line of rl) {
  if (!line.trim()) continue;
  let item;
  try { item = JSON.parse(line); } catch { continue; }
  if (!item.palabra) continue;
  batch.push(item);
  lines++;
  if (batch.length >= 1000) {
    await send(batch, false);
    sent += batch.length;
    batch = [];
    console.log(`Importadas ${sent} palabras...`);
  }
}
if (batch.length) {
  await send(batch, false);
  sent += batch.length;
}
const result = await send([], true);
console.log(JSON.stringify({ filasProcesadas: lines, filasEnviadas: sent, resultado: result }, null, 2));
