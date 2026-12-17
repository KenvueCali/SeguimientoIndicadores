#!/usr/bin/env node
/**
 * Importa un JSONL preparado a la caché local de Papa Caliente.
 * Requiere SUPABASE_URL y SUPABASE_SERVICE_ROLE_KEY en el entorno.
 * La carga usa lotes pequeños y publica staging en transacciones acotadas.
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

const headers = {
  apikey: key,
  Authorization: `Bearer ${key}`,
  'Content-Type': 'application/json',
};

const postRpc = async (name, payload) => {
  const endpoint = `${url}/rest/v1/rpc/${name}`;
  let lastError;
  for (let attempt = 1; attempt <= 5; attempt++) {
    try {
      const response = await fetch(endpoint, {
        method: 'POST',
        headers,
        body: JSON.stringify(payload),
      });
      const body = await response.text();
      if (!response.ok) {
        const error = new Error(`Supabase ${response.status}: ${body.slice(0, 1200)}`);
        if (response.status < 500 && response.status !== 429) throw error;
        lastError = error;
      } else {
        return body ? JSON.parse(body) : {};
      }
    } catch (error) {
      lastError = error;
      if (/Supabase 4\d\d/.test(error.message) && !/Supabase 429/.test(error.message)) throw error;
    }
    if (attempt < 5) await new Promise(resolve => setTimeout(resolve, attempt * 2000));
  }
  throw lastError;
};

let batch = [];
let sent = 0;
let lines = 0;
const rl = readline.createInterface({ input: fs.createReadStream(file), crlfDelay: Infinity });

for await (const line of rl) {
  if (!line.trim()) continue;
  let item;
  try { item = JSON.parse(line); } catch { continue; }
  if (!item.palabra) continue;
  batch.push(item);
  lines++;
  if (batch.length >= 200) {
    await postRpc('papa_caliente_sync_importar_lexico', {
      p_items: batch, p_version: version, p_final: false,
    });
    sent += batch.length;
    batch = [];
    if (sent % 10000 === 0) console.log(`Preparadas ${sent} palabras para publicación...`);
  }
}
if (batch.length) {
  await postRpc('papa_caliente_sync_importar_lexico', {
    p_items: batch, p_version: version, p_final: false,
  });
  sent += batch.length;
}
console.log(`Preparación completa: ${sent} palabras. Iniciando publicación por lotes...`);

let cursor = '';
let published = 0;
let done = false;
while (!done) {
  const raw = await postRpc('papa_caliente_sync_publicar_lote', {
    p_version: version,
    p_despues_de: cursor,
    p_limite: 1000,
  });
  const result = Array.isArray(raw) ? raw[0] : raw;
  const count = Number(result?.publicadas_lote || 0);
  published += count;
  cursor = result?.siguiente_cursor || cursor;
  done = result?.hay_mas === false;
  if (count === 0 && !done) {
    throw new Error('La publicación no avanzó; se detuvo para evitar un ciclo infinito.');
  }
  if (published % 20000 < 1000 || done) {
    console.log(`Publicadas ${published} palabras...`);
  }
}

console.log(JSON.stringify({
  filasProcesadas: lines,
  filasEnviadas: sent,
  filasPublicadas: published,
  version,
  sincronizacionCompleta: done,
}, null, 2));
