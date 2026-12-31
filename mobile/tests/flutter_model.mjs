// Check the packaged libraries, including both architectures of the simulator archive.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';

const pkg = process.argv[2] ?? 'target/mobile/dist/chotu_tts';
const name = 'chotu_v0_3_stream_fp32.ctts';
const model = readFileSync(join('target/mobile', name));
const hash = createHash('sha256').update(model).digest('hex');
assert(readFileSync('mobile/weights.sha256', 'utf8').split(/\r?\n/).includes(hash + '  ' + name),
  'invalid FP32 reference weights');
const header = model.subarray(0, 8); // CTTS magic and version, before the precision flags
function verify(path, expected) {
  const bytes = readFileSync(join(pkg, path));
  let count = 0;
  for (let offset = bytes.indexOf(header); offset !== -1; offset = bytes.indexOf(header, offset + 1)) {
    assert(bytes.subarray(offset, offset + model.length).equals(model), 'unexpected weights: ' + path);
    count++;
  }
  assert.equal(count, expected, 'missing or duplicate FP32 weights: ' + path);
}
for (const abi of ['arm64-v8a', 'armeabi-v7a']) {
  verify('android/src/main/jniLibs/' + abi + '/libchotu_tts.so', 1);
}
const xc = 'ios/Frameworks/ChotuTTS.xcframework/';
verify(xc + 'ios-arm64/libChotuTTS.a', 1);
verify(xc + 'ios-arm64_x86_64-simulator/libChotuTTS.a', 2);
console.log('Flutter FP32 verified: ' + hash);
