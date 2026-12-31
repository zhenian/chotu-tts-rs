import { flutter } from './verify_model.mjs';

flutter(process.argv[2] ?? 'target/mobile/dist/chotu_tts');
console.log('Flutter FP32 verified');
