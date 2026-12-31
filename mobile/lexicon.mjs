// Build-only adapter. Neither the JS runtime nor its segmenter ships in the SDK.
import { readFileSync, writeFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';
import { pinyin } from '../demo/vendor/pinyin-pro.mjs';
import { BilingualG2P, decodeLexicon, EN_LETTERS, TECH_IPA, SPELL_ACRONYMS,
  NEUTRAL_SECOND, YI_KEEP_FIRST, ZH_WORD_TONE_FIX } from '../demo/g2p.js';

const out = process.argv[2];
const root = fileURLToPath(new URL('../', import.meta.url));
const read = path => readFileSync(join(root, path));
const save = (path, data) => writeFileSync(join(out, path), data);
const model = process.argv[3] ?? 'chotu_v0_3_stream_fp32.ctts';
const weights = read('target/mobile/' + model);
const digest = createHash('sha256').update(weights).digest('hex');
assert(read('mobile/weights.sha256').toString().split(/\r?\n/).includes(digest + '  ' + model),
  'invalid weights: ' + model);
save('model.ctts', weights);
const voices = {
  zf_wenjing: '01d4e821ebf3363b0b85cdc13674dd7e51fca751d09a22b727217d197b87c5a6',
  zm_zheyuan: '511f13b4583ef9b60b43d1c896f46024a15da661f2503ac90d25266b08b615b3',
};
for (const [voice, sha] of Object.entries(voices)) {
  const bytes = read('demo/models/voices/' + voice + '.bin');
  assert.equal(createHash('sha256').update(bytes).digest('hex'), sha, 'invalid voice: ' + voice);
  assert.equal(bytes.length, 224 * 4);
  for (let i = 0; i < 224; ++i) assert(Number.isFinite(bytes.readFloatLE(4*i)));
  save(voice + '.bin', bytes);
}
const vocab = JSON.parse(read('demo/models/vocab.json'));
const en = decodeLexicon(read('demo/data/en_lexicon.clex'));
const g = new BilingualG2P(vocab, JSON.parse(read('demo/data/zh_pinyin_ipa.json')), en);
const opts = {type:'array', toneType:'num', toneSandhi:false};
const ipa = py => g._pyToIpa(py);
const singles = [];
for (let code = 0x4e00; code <= 0x9fff; ++code) {
  const char = String.fromCodePoint(code);
  // The standalone character 了 is pronounced liao3, the particle is le0.
  singles.push(ipa(char === '了' ? 'le0' : pinyin(char, opts)[0]));
}
save('han.txt', singles.join('\n')+'\n');

// Extract just the phrase keys from the checked-in dictionary. Resolve readings
// via the public API (including disambiguation), never by evaluating source text.
const vendor = read('demo/vendor/pinyin-pro.mjs').toString();
const keys = new Set([...vendor.matchAll(/[{,]([\u4e00-\u9fff]{2,}):"[^"]+"/gu)].map(m=>m[1]));
assert(keys.size > 2000 && keys.has('重庆') && keys.has('行长'), 'check pinyin-pro dictionary format');
for (const word of [...NEUTRAL_SECOND, ...YI_KEEP_FIRST, ...Object.keys(ZH_WORD_TONE_FIX)]) keys.add(word);
const words = [];
let longest = 0;
for (const word of keys) {
  const py = ZH_WORD_TONE_FIX[word] ?? pinyin(word,opts);
  if (NEUTRAL_SECOND.has(word)) py[1] = py[1].replace(/[1-5]$/, '0');
  const sounds = py.map(ipa);
  if (sounds.length !== word.length || sounds.some(s=>!s)) continue;
  words.push(word+'\t'+sounds.join(' '));
  longest = Math.max(longest, word.length);
}
save('words.tsv', words.join('\n'));
save('en.tsv', Object.entries({...en,...TECH_IPA}).map(([w,v])=>w+'\t'+v).join('\n'));
const list = xs => '&'+JSON.stringify([...xs]);
save('constants.rs', [
  'const MAX_WORD: usize = '+longest+';',
  'const KEEP: &[&str] = '+list(YI_KEEP_FIRST)+';',
  'const SPELL: &[&str] = '+list(SPELL_ACRONYMS)+';',
  'const LETTERS: &[&str] = '+list(Object.values(EN_LETTERS))+';',
  'fn token(ch: char) -> Option<u32> { match ch as u32 {',
  ...Object.entries(vocab).map(([ch,n])=> '    '+ch.codePointAt(0)+' => Some('+n+'),'),
  '    _ => None, } }',
].join('\n'));
