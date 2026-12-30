// Verify that the fixtures used by cargo test still agree with the Web demo.
import { readFileSync } from 'node:fs';
import { strict as assert } from 'node:assert';
import { BilingualG2P, decodeLexicon } from '../../demo/g2p.js';

const read = name => readFileSync(new URL(name, import.meta.url));
const frontend = new BilingualG2P(
  JSON.parse(read('../../demo/models/vocab.json')),
  JSON.parse(read('../../demo/data/zh_pinyin_ipa.json')),
  decodeLexicon(read('../../demo/data/en_lexicon.clex')),
);
const fixtures = read('g2p.tsv').toString().trimEnd().split('\n');
for (const row of fixtures) {
  const [, input, ipa, tokens] = row.split('\t');
  const actual = frontend.ids(input);
  assert.equal(actual.ipa, ipa, input);
  assert.deepEqual(actual.ids, tokens.split(' ').map(Number), input);
}
console.log(`Web G2P matches all ${fixtures.length} mobile fixtures.`);
