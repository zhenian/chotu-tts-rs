// Check the packaged libraries, including both architectures of the simulator archive.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';

const root = fileURLToPath(new URL('../../', import.meta.url));
const name = 'chotu_v0_3_stream_fp32.ctts';
const model = readFileSync(join(root, 'target/mobile', name));
const hash = createHash('sha256').update(model).digest('hex');
assert(readFileSync(join(root, 'mobile/weights.sha256'), 'utf8').split(/\r?\n/).includes(hash + '  ' + name),
  'invalid FP32 reference weights');
const header = model.subarray(0, 8); // CTTS magic and version, before the precision flags
function verify(path, bytes = readFileSync(path)) {
  const offset = bytes.indexOf(header);
  assert(offset >= 0, 'missing weights: ' + path);
  assert(bytes.subarray(offset, offset + model.length).equals(model), 'unexpected weights: ' + path);
  assert.equal(bytes.indexOf(header, offset + 1), -1, 'duplicate weights: ' + path);
}

function android(dir) {
  for (const abi of ['arm64-v8a', 'armeabi-v7a']) {
    verify(join(dir, abi, 'libchotu_tts.so'));
  }
}

function ios(dir) {
  verify(join(dir, 'ios-arm64/libChotuTTS.a'));
  const path = join(dir, 'ios-arm64_x86_64-simulator/libChotuTTS.a');
  const fat = readFileSync(path);
  // lipo's fat_header and fat_arch entries use big-endian integers.
  assert.equal(fat.readUInt32BE(0), 0xcafebabe, 'expected universal simulator library');
  assert.equal(fat.readUInt32BE(4), 2);
  const cpus = new Set([0x0100000c, 0x01000007]); // arm64 and x86_64
  for (let i = 0; i < 2; i++) {
    const entry = 8 + i * 20;
    const cpu = fat.readUInt32BE(entry);
    const start = fat.readUInt32BE(entry + 8);
    const size = fat.readUInt32BE(entry + 12);
    assert(cpus.delete(cpu), 'unexpected simulator architecture');
    assert(start + size <= fat.length, 'truncated simulator library');
    verify(path + ' cpu ' + cpu, fat.subarray(start, start + size));
  }
}

export function flutter(pkg) {
  android(join(pkg, 'android/src/main/jniLibs'));
  ios(join(pkg, 'ios/Frameworks/ChotuTTS.xcframework'));
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const [platform, dir] = process.argv.slice(2);
  assert(dir && ['android', 'ios'].includes(platform), 'expected android|ios and library directory');
  if (platform === 'android') android(dir);
  else ios(dir);
  console.log(platform + ' FP32 verified: ' + hash);
}
