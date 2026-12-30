// Changes a few places in Immich's server for Harrbor's features. A place that
// looks different in a new version is left as it is, with the rest of its
// feature.
//   node server.mjs <server/dist> <features.json>
import { execFileSync } from 'node:child_process';
import { copyFileSync, existsSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import path from 'node:path';

const [dist, features] = process.argv.slice(2);
const IMPORT = "import { harrborIsOn } from '../harrbor.js';\n";

const CHANGES = [
  {
    feature: 'newest_first',
    file: 'repositories/job.repository.js',
    edits: [
      [
        '            case JobName.PersonGenerateThumbnail: {\n',
        "            case JobName.AssetGenerateThumbnails: {\n                return harrborIsOn('newest_first') ? { lifo: true } : null;\n            }\n",
        'before',
      ],
    ],
  },
  {
    feature: 'newest_first',
    file: 'repositories/asset-job.repository.js',
    edits: [
      [
        '            return or(conditions);\n        }))\n            .stream();\n    }\n    getForMigrationJob(',
        "            return or(conditions);\n        }))\n            .$if(harrborIsOn('newest_first'), (qb) => qb.orderBy('asset.localDateTime', 'asc'))\n            .stream();\n    }\n    getForMigrationJob(",
      ],
    ],
  },
  {
    // In an album only a stack whose first picture is in it too becomes one.
    feature: 'album_stacks',
    file: 'repositories/asset.repository.js',
    edits: [
      [
        ".where((eb) => eb.or([eb('asset.stackId', 'is', null), eb(eb.table('stack'), 'is not', null)])))",
        `.where((eb) => eb.or([
            eb('asset.stackId', 'is', null),
            eb(eb.table('stack'), 'is not', null),
            ...(options.albumId ? [eb.not(eb.exists(eb
                .selectFrom('stack as whole')
                .innerJoin('album_asset as first', 'first.assetId', 'whole.primaryAssetId')
                .whereRef('whole.id', '=', 'asset.stackId')
                .where('first.albumId', '=', asUuid(options.albumId))))] : []),
        ])))`,
      ],
      [
        ".whereRef('stack.primaryAssetId', '!=', 'asset.id'))))",
        `.whereRef('stack.primaryAssetId', '!=', 'asset.id')
            .$if(!!options.albumId, (qb) => qb
            .innerJoin('album_asset as first', 'first.assetId', 'stack.primaryAssetId')
            .where('first.albumId', '=', asUuid(options.albumId))))))`,
      ],
    ],
  },
];

const HELPER = `import { readFileSync, statSync } from 'node:fs';
const FILE = ${JSON.stringify(features)};
let off = [], seen = 0, looked = 0;
/** Harrbor's switches. On when they cannot be read. */
export function harrborIsOn(feature) {
    const now = Date.now();
    if (now - looked > 2000) {
        looked = now;
        try {
            const { mtimeMs } = statSync(FILE);
            if (mtimeMs !== seen) {
                off = JSON.parse(readFileSync(FILE, 'utf8')).off ?? [];
                seen = mtimeMs;
            }
        }
        catch { }
    }
    return !off.includes(feature);
}
`;

writeFileSync(path.join(dist, 'harrbor.js'), HELPER);
for (const { feature, file, edits } of CHANGES) {
  const at = path.join(dist, file);
  const kept = `${at}.before-harrbor`;
  try {
    // Starting again starts from Immich's own file.
    if (!existsSync(kept)) copyFileSync(at, kept);
    let text = readFileSync(kept, 'utf8');
    for (const [from, to, how] of edits) {
      if (text.split(from).length !== 2) throw new Error('looks different in this version');
      text = text.replace(from, () => (how === 'before' ? to + from : to));
    }
    if (edits.length > 0 && text.includes('harrborIsOn(')) text = IMPORT + text;
    const next = `${at}.new.mjs`;
    writeFileSync(next, text);
    execFileSync(process.execPath, ['--check', next]);
    rmSync(next);
    writeFileSync(at, text);
  } catch (error) {
    if (existsSync(kept)) copyFileSync(kept, at);
    rmSync(`${at}.new.mjs`, { force: true });
    console.warn(`Harrbor: ${feature} left out of ${file}: ${String(error.message ?? error).split('\n')[0]}`);
  }
}
