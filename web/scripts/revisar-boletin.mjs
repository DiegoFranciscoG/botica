// Lee un boletín completo con los mismos decodificadores que usa la página.
//   node scripts/revisar-boletin.mjs CARPETA      (después de "gleam build")
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { parse } from "../build/dev/javascript/gleam_json/gleam/json.mjs";
import { entries_decoder, index_decoder } from "../build/dev/javascript/botica_core/botica_core/bulletin.mjs";

const folder = process.argv[2] ?? "public/bulletin";
const read = (path, decoder) => {
  const result = parse(readFileSync(path, "utf8"), decoder);
  if (!result.isOk()) throw new Error(`${path} no tiene el formato que espera la página`);
  return result[0];
};

const index = read(join(folder, "index.json"), index_decoder());
let files = 0;
for (const [kind, items] of [["hospitals", index.hospitals], ["medicines", index.medicines]]) {
  for (const item of items.toArray().filter((i) => i.tracked > 0)) {
    const entries = read(join(folder, kind, `${item.id}.json`), entries_decoder()).toArray();
    if (entries.length !== item.tracked) throw new Error(`${item.id}: el índice dice ${item.tracked} y hay ${entries.length}`);
    files += 1;
  }
  const spare = safeList(join(folder, kind)).length - items.toArray().filter((i) => i.tracked > 0).length;
  if (spare > 0) throw new Error(`${kind}: sobran ${spare} archivos que el índice no nombra`);
}
console.log(`Boletín en orden: índice y ${files} archivos de compras.`);

function safeList(path) {
  try {
    return readdirSync(path);
  } catch {
    return [];
  }
}
