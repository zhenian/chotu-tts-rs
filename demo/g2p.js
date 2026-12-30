// Exact browser port of Chotu-TTS v0.3 bilingual_frontend.py (0-byte vocab.json diff).
import { pinyin } from "./vendor/pinyin-pro.mjs";

/** Decodes lossless CLEX v1 columnar binary lexicon into a word -> IPA dictionary. */
export function decodeLexicon(input) {
  const bytes = input instanceof Uint8Array ? input : new Uint8Array(input);
  if (
    bytes.byteLength < 12 ||
    bytes[0] !== 0x43 ||
    bytes[1] !== 0x4c ||
    bytes[2] !== 0x45 ||
    bytes[3] !== 0x58
  ) {
    throw new Error("Invalid CLEX lexicon: missing CLEX magic header");
  }
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const version = view.getUint16(4, true);
  if (version !== 1) throw new Error(`Unsupported CLEX lexicon version: ${version}`);
  const count = view.getUint32(6, true);
  const symByteLen = view.getUint16(10, true);

  let off = 12;
  const td = new TextDecoder("utf-8");
  const syms = [...td.decode(bytes.subarray(off, off + symByteLen))];
  off += symByteLen;

  const pfxLens = bytes.subarray(off, off + count);
  off += count;
  const sufLens = bytes.subarray(off, off + count);
  off += count;

  let totalSuf = 0;
  for (let i = 0; i < count; i++) totalSuf += sufLens[i];
  const sufBytes = bytes.subarray(off, off + totalSuf);
  off += totalSuf;

  const ipaLens = bytes.subarray(off, off + count);
  off += count;

  let totalIpa = 0;
  for (let i = 0; i < count; i++) totalIpa += ipaLens[i];
  if (off + totalIpa !== bytes.byteLength) {
    throw new Error("Corrupt CLEX lexicon: payload length mismatch");
  }
  const ipaIds = bytes.subarray(off, off + totalIpa);

  const out = Object.create(null);
  const wordBuf = new Uint8Array(256);
  let prevLen = 0;
  let sOff = 0;
  let iOff = 0;

  for (let idx = 0; idx < count; idx++) {
    const p = pfxLens[idx];
    const sl = sufLens[idx];
    const il = ipaLens[idx];
    wordBuf.set(sufBytes.subarray(sOff, sOff + sl), p);
    sOff += sl;
    prevLen = p + sl;
    const word = td.decode(wordBuf.subarray(0, prevLen));
    let ipa = "";
    for (let k = 0; k < il; k++) ipa += syms[ipaIds[iOff + k]];
    iOff += il;
    out[word] = ipa;
  }
  return out;
}

const CJK_RE = /[\u4e00-\u9fff]/;
const LATIN_RE = /[A-Za-z][A-Za-z0-9'’\-\.]*(?:\s+[A-Za-z][A-Za-z0-9'’\-\.]*)*/g;
const ACRONYM_RE = /^[A-Z]{2,5}$/;
const ALNUM_SPLIT_RE = /^([A-Za-z]{1,6})(\d+)$/;
const TONES = new Set(["→", "↗", "↓", "↘"]);

const SPELL_ACRONYMS = new Set([
  "AI", "API", "ASR", "CI", "CD", "CLI", "CPU", "CSS", "CSV", "DB", "DNS",
  "FPS", "GPU", "HTML", "HTTP", "HTTPS", "ID", "IO", "LLM", "ML", "OS",
  "PDF", "PNG", "PR", "QA", "QPS", "RGB", "RPC", "RTF", "RTT", "SDK",
  "SQL", "SSH", "SSL", "TCP", "TLS", "TPS", "TTS", "UDP", "UI", "URI",
  "URL", "UTF", "UX", "WAV", "XML",
]);

const TECH_IPA = {
  JSON: "ʤˈAsᵊn",
  ONNX: "ˈɑnɪks",
  CUDA: "kˈudə",
  WASM: "wˈɑzᵊm",
  YAML: "jˈæmᵊl",
  INT: "ˈɪnt",
  UINT: "jˈuˌɪnt",
  NUMPY: "nˈʌmpˌI",
  PYTORCH: "pˈItˌɔɹʧ",
  PYTHON: "pˈIθˌɑn",
  GITHUB: "ɡˈɪthˌʌb",
  GITLAB: "ɡˈɪtlˌæb",
  RUST: "ɹˈʌst",
  LINUX: "lˈɪnəks",
  DOCKER: "dˈɑkɚ",
  MACOS: "mˈækˌOˌɛs",
  IOS: "ˈIˌOˌɛs",
  LORA: "lˈɔɹə",
  DORA: "dˈɔɹə",
  GGUF: "ʤˈiʤˌijˌuˌɛf",
  SAFETENSORS: "sˈAftˌɛnsɚz",
  KUBERNETES: "kˌubɚnˈɛtiz",
  TENSA: "tˈɛnsə",
  TENSOR: "tˈɛnsɚ",
  QWEN: "ʧwˈɛn",
  LLAMA: "lˈɑmə",
  DEEPSEEK: "dˈipsˌik",
  GEMINI: "ʤˈɛmənˌI",
  CLAUDE: "klˈɔd",
  OPENAI: "ˈOpənˌAˌI",
  AWS: "ˈAdˌʌbᵊljˌuˌɛs",
  GCP: "ʤˈisˌipˌi",
  GRPC: "ʤˈiˌɑɹpˌisˌi",
  OAUTH: "ˈOˌɔθ",
  JWT: "ʤˈAdˌʌbᵊljˌutˌi",
  SIMD: "sˈɪmdˌi",
  WEBGPU: "wˈɛbʤˌipˌijˌu",
  TYPESCRIPT: "tˈIpskɹˌɪpt",
  JAVASCRIPT: "ʤˈɑvəskɹˌɪpt",
  POSTGRES: "pˈOstɡɹˌɛs",
  REDIS: "ɹˈɛdɪs",
  KAFKA: "kˈɑfkə",
  FASTAPI: "fˈæstˌApˌiˌI",
  NEXTJS: "nˈɛkstʤˌAˌɛs",
  RUNTIME: "ɹˈʌntˌIm",
  CHOTU: "ʧˈOtu",
  TTS: "tˈitˌiˌɛs",
  FFT: "ˌɛfˌɛftˈi",
  CDN: "sˌidˌiˈɛn",
  WEBASSEMBLY: "wˈɛbəsˌɛmbli",
  CARPLAY: "kˈɑɹplˌA",
  MEDIASESSION: "mˈidijəsˌɛʃᵊn",
  UNSAFE: "ˌʌnsˈAf",
};

const ZH_WORD_TONE_FIX = {
  轻量: ["qing1", "liang4"],
  重量: ["zhong4", "liang4"],
  容量: ["rong2", "liang4"],
  质量: ["zhi4", "liang4"],
  能量: ["neng2", "liang4"],
  流量: ["liu2", "liang4"],
  批量: ["pi1", "liang4"],
};

const EN_LETTERS = {
  A: "ˈA", B: "bˈi", C: "sˈi", D: "dˈi", E: "ˈi",
  F: "ˈɛf", G: "ʤˈi", H: "ˈAʧ", I: "ˈI", J: "ʤˈA",
  K: "kˈA", L: "ˈɛl", M: "ˈɛm", N: "ˈɛn", O: "ˈO",
  P: "pˈi", Q: "kjˈu", R: "ˈɑɹ", S: "ˈɛs", T: "tˈi",
  U: "jˈu", V: "vˈi", W: "dˈʌbᵊljˌu", X: "ˈɛks", Y: "wˈI", Z: "zˈi",
};

const NEUTRAL_SECOND = new Set([
  "认识", "知道", "时候", "朋友", "东西", "事情", "地方", "什么", "怎么",
  "喜欢", "明白", "告诉", "意思", "关系", "便宜", "清楚", "舒服", "麻烦",
  "客气", "玻璃", "衣服", "眼睛", "耳朵", "头发", "名字", "声音", "太阳",
  "月亮", "先生", "学生", "医生", "我们", "你们", "他们", "她们", "它们",
]);

const YI_KEEP_FIRST = new Set(["第一", "第二", "第三", "统一", "之一", "唯一", "单一", "一一"]);
const CN_DIGITS = "零一二三四五六七八九";
const PUNCT_MAP = {
  "，": ",", "。": ".", "？": "?", "！": "!", "、": ",",
  "；": ";", "：": ":", "（": "(", "）": ")", "《": "“", "》": "”",
  "“": "“", "”": "”", "—": ",", "–": ",", "…": ".",
};

function mapPunct(s) {
  let out = "";
  for (const ch of s) out += PUNCT_MAP[ch] ?? ch;
  return out;
}

function intToZh(n) {
  if (n === 0) return "零";
  if (n >= 100000000) {
    const hi = Math.floor(n / 100000000);
    const lo = n % 100000000;
    return intToZh(hi) + "亿" + (lo === 0 ? "" : (lo < 10000000 ? "零" : "") + intToZh(lo));
  }
  if (n >= 10000) {
    const hi = Math.floor(n / 10000);
    const lo = n % 10000;
    return intToZh(hi) + "万" + (lo === 0 ? "" : (lo < 1000 ? "零" : "") + intToZh(lo));
  }
  const units = [[1000, "千"], [100, "百"], [10, "十"], [1, ""]];
  const out = [];
  let needZero = false;
  for (const [u, sym] of units) {
    const d = Math.floor(n / u);
    n %= u;
    if (d > 0) {
      if (needZero && out.length > 0) out.push("零");
      needZero = false;
      if (!(u === 10 && d === 1 && out.length === 0)) out.push(CN_DIGITS[d]);
      if (sym) out.push(sym);
    } else if (out.length > 0) {
      needZero = true;
    }
  }
  return out.join("");
}

function normalizeZhNumbers(text) {
  if (!CJK_RE.test(text)) return text;
  text = text.replace(/(\d+)\s*[×xX]\s*(\d+)/g, (_, a, b) => intToZh(parseInt(a, 10)) + "乘" + intToZh(parseInt(b, 10)));
  text = text.replace(/(\d+(?:\.\d+)?)%/g, (_, val) => {
    if (val.includes(".")) {
      const [a, b] = val.split(".", 2);
      return "百分之" + intToZh(parseInt(a, 10)) + "点" + [...b].map((c) => CN_DIGITS[+c]).join("");
    }
    return "百分之" + intToZh(parseInt(val, 10));
  });
  text = text.replace(/(\d{4})年/g, (_, y) => [...y].map((c) => CN_DIGITS[+c]).join("") + "年");
  text = text.replace(/(?<![A-Za-z0-9])\d+(?:\.\d+)?(?![A-Za-z0-9])/g, (s) => {
    if (s.includes(".")) {
      const [a, b] = s.split(".", 2);
      return intToZh(parseInt(a, 10)) + "点" + [...b].map((c) => CN_DIGITS[+c]).join("");
    }
    if (s.length > 8 || (s.length > 1 && s[0] === "0")) {
      return [...s].map((c) => CN_DIGITS[+c]).join("");
    }
    return intToZh(parseInt(s, 10));
  });
  return text;
}

function demoteStress(ipa) {
  return ipa.replaceAll("ˈ", "ˌ");
}

function joinCompactEn(parts) {
  const clean = parts.map((p) => p.trim()).filter(Boolean);
  if (!clean.length) return "";
  if (clean.length === 1) return clean[0];
  return clean[0] + clean.slice(1).map(demoteStress).join("");
}

function isLetterAcronym(tok) {
  if (!ACRONYM_RE.test(tok)) return false;
  if (TECH_IPA[tok]) return false;
  if (SPELL_ACRONYMS.has(tok)) return true;
  return !/[AEIOU]/.test(tok);
}

function charTone(ph) {
  for (const c of ph) if (TONES.has(c)) return c;
  return "";
}

function setTone(ph, tone) {
  if ([...ph].some((c) => TONES.has(c))) {
    return ph.replace(/[→↗↓↘]/, tone);
  }
  if (!tone) return ph;
  if (ph.endsWith("n") || ph.endsWith("ŋ")) {
    return ph.slice(0, -1) + tone + ph.slice(-1);
  }
  return ph + tone;
}

function intToEnWords(n) {
  const ones = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine",
    "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"];
  const tens = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"];
  if (n < 20) return [ones[n]];
  if (n < 100) {
    const t = Math.floor(n / 10), r = n % 10;
    return r ? [tens[t], ones[r]] : [tens[t]];
  }
  if (n < 1000) {
    const h = Math.floor(n / 100), r = n % 100;
    return r ? [ones[h], "hundred", ...intToEnWords(r)] : [ones[h], "hundred"];
  }
  if (n < 1000000) {
    const th = Math.floor(n / 1000), r = n % 1000;
    return r ? [...intToEnWords(th), "thousand", ...intToEnWords(r)] : [...intToEnWords(th), "thousand"];
  }
  return [...String(n)].map((d) => ones[+d]);
}

function fallbackWordIpa(word) {
  const rules = [
    ["tion", "ʃᵊn"], ["sion", "ʒᵊn"], ["ch", "ʧ"], ["sh", "ʃ"], ["th", "θ"],
    ["ph", "f"], ["ng", "ŋ"], ["qu", "kw"], ["ck", "k"], ["ee", "i"], ["oo", "u"],
    ["ai", "A"], ["ay", "A"], ["ea", "i"], ["ou", "W"], ["ow", "O"], ["oi", "Y"],
    ["oy", "Y"], ["ar", "ɑɹ"], ["er", "ɚ"], ["ir", "ɜɹ"], ["or", "ɔɹ"], ["ur", "ɜɹ"],
  ];
  const single = {
    a: "æ", b: "b", c: "k", d: "d", e: "ɛ", f: "f", g: "ɡ", h: "h", i: "ɪ",
    j: "ʤ", k: "k", l: "l", m: "m", n: "n", o: "ɑ", p: "p", q: "k", r: "ɹ",
    s: "s", t: "t", u: "ʌ", v: "v", w: "w", x: "ks", y: "j", z: "z",
  };
  let s = word.toLowerCase();
  let out = "";
  let i = 0;
  while (i < s.length) {
    let matched = false;
    for (const [pat, rep] of rules) {
      if (s.startsWith(pat, i)) {
        out += rep;
        i += pat.length;
        matched = true;
        break;
      }
    }
    if (!matched) {
      out += single[s[i]] ?? "";
      i += 1;
    }
  }
  return out;
}

const TONE_NUM_TO_SYM = { "1": "→", "2": "↗", "3": "↓", "4": "↘", "5": "", "0": "" };

export class BilingualG2P {
  constructor(vocab, zhTable, enLexicon) {
    this.vocab = vocab;
    this.zhBase = zhTable.base;
    this.zhExact = zhTable.exact;
    this.enLex = enLexicon;
    this.zhSegmenter = typeof Intl !== "undefined" && Intl.Segmenter
      ? new Intl.Segmenter("zh-CN", { granularity: "word" })
      : null;
  }

  _pyToIpa(pyNum) {
    const clean = pyNum.toLowerCase().replace("ü", "v").replace("u:", "v");
    if (this.zhExact[clean]) return this.zhExact[clean];
    const m = clean.match(/^([a-z]+)([0-5]?)$/);
    if (!m) return "";
    const base = m[1];
    const tNum = m[2] || "5";
    const tSym = TONE_NUM_TO_SYM[tNum] ?? "";
    if (this.zhBase[base]) {
      return this.zhBase[base].replace("{T}", tSym);
    }
    return "";
  }

  _enWordIpa(word) {
    const w = word.replaceAll("’", "'").trim();
    if (!w) return "";
    const up = w.toUpperCase();
    if (TECH_IPA[up]) return TECH_IPA[up];
    if (isLetterAcronym(w)) return joinCompactEn([...w].map((c) => EN_LETTERS[c]));
    if (/^\d+$/.test(w)) {
      const n = parseInt(w, 10);
      if (this.enLex[w]) return this.enLex[w];
      return intToEnWords(n).map((x) => this.enLex[x] || fallbackWordIpa(x)).join(" ");
    }
    const low = w.toLowerCase();
    if (this.enLex[low]) return this.enLex[low];
    // Handle hyphenated words like ultra-low or Chotu-TTS (preserve casing for acronyms!)
    if (w.includes("-")) {
      return w.split("-").filter(Boolean).map((p) => this._enWordIpa(p)).join(" ");
    }
    // Simple plural / past / gerund stemming fallback
    if (low.endsWith("s") && low.length > 3 && this.enLex[low.slice(0, -1)]) {
      return this.enLex[low.slice(0, -1)] + "z";
    }
    if (low.endsWith("ed") && low.length > 4 && this.enLex[low.slice(0, -2)]) {
      return this.enLex[low.slice(0, -2)] + "d";
    }
    if (low.endsWith("ing") && low.length > 5 && this.enLex[low.slice(0, -3)]) {
      return this.enLex[low.slice(0, -3)] + "ɪŋ";
    }
    return fallbackWordIpa(low);
  }

  _enSentenceIpa(text) {
    const tokens = text.match(/[A-Za-z0-9'’-]+|[,.\?!;:\(\)“”"-]/g) || [];
    const parts = [];
    for (const tok of tokens) {
      if (/^[,.\?!;:\(\)“”"-]$/.test(tok)) {
        if (parts.length > 0 && parts[parts.length - 1] === " ") parts.pop();
        parts.push(tok);
      } else {
        const up = tok.toUpperCase();
        const mAlnum = tok.match(ALNUM_SPLIT_RE);
        let ipa;
        if (TECH_IPA[up]) {
          ipa = TECH_IPA[up];
        } else if (mAlnum) {
          ipa = this._alnumIpa(mAlnum[1].toUpperCase(), mAlnum[2]);
        } else if (isLetterAcronym(tok)) {
          ipa = joinCompactEn([...tok].map((c) => EN_LETTERS[c]));
        } else {
          ipa = this._enWordIpa(tok);
        }
        if (parts.length > 0 && parts[parts.length - 1] !== " ") parts.push(" ");
        parts.push(ipa);
      }
    }
    return parts.join("").replace(/\s+([,.?!;:])/g, "$1").replace(/\s+/g, " ").trim();
  }

  _alnumIpa(pfx, num) {
    const numIpa = this._enWordIpa(num).replaceAll("T", "t").trim();
    let pfxIpa;
    if (TECH_IPA[pfx]) {
      pfxIpa = TECH_IPA[pfx];
    } else if (
      pfx.length === 1 ||
      (pfx.length <= 3 && (SPELL_ACRONYMS.has(pfx) || !/[AEIOU]/.test(pfx)))
    ) {
      pfxIpa = joinCompactEn([...pfx].map((c) => EN_LETTERS[c]));
    } else {
      pfxIpa = this._enWordIpa(pfx.toLowerCase()).trim();
    }
    return `${pfxIpa} ${numIpa}`.trim();
  }

  _segmentZh(clause) {
    if (this.zhSegmenter) {
      const words = [];
      for (const seg of this.zhSegmenter.segment(clause)) {
        if (seg.segment.trim()) words.push(seg.segment);
      }
      return words;
    }
    return [...clause].filter((c) => c.trim());
  }

  _zhSandhiTokens(text) {
    const clauses = text.split(/([，。？！、；：（）《》,.?!;:])/);
    const units = [];
    for (const rawClause of clauses) {
      const clause = rawClause.trim();
      if (!clause) continue;
      if (!CJK_RE.test(clause)) {
        const p = mapPunct(clause).trim();
        if (p) units.push([p, p]);
        continue;
      }
      // Run pinyin-pro on the trimmed clause (strip spaces so char indices align 1:1 with words!)
      const cleanClause = clause.replace(/\s+/g, "");
      const pyArr = pinyin(cleanClause, { toneType: "num", type: "array", nonZh: "consecutive" });
      const charPy = [];
      let pi = 0;
      for (const ch of cleanClause) {
        if (CJK_RE.test(ch)) {
          charPy.push(pyArr[pi] || "");
          pi += 1;
        } else {
          charPy.push(null);
          if (pi < pyArr.length && pyArr[pi] === ch) pi += 1;
        }
      }
      for (const [phrase, pys] of Object.entries(ZH_WORD_TONE_FIX)) {
        let from = 0;
        while ((from = cleanClause.indexOf(phrase, from)) !== -1) {
          for (let k = 0; k < pys.length; k++) charPy[from + k] = pys[k];
          from += phrase.length;
        }
      }
      const words = this._segmentZh(cleanClause);
      const entries = [];
      let charIdx = 0;
      for (let wi = 0; wi < words.length; wi++) {
        const w = words[wi];
        const wChars = [...w];
        const startIdx = charIdx;
        charIdx += wChars.length;
        if (!CJK_RE.test(w)) {
          entries.push([wi, w, mapPunct(w)]);
          continue;
        }
        const pairs = wChars.map((ch, k) => {
          const py = charPy[startIdx + k] || pinyin(ch, { toneType: "num" });
          return [ch, this._pyToIpa(py)];
        });
        if (NEUTRAL_SECOND.has(w) && pairs.length === 2) {
          pairs[1][1] = setTone(pairs[1][1], "");
        }
        for (const [ch, ph] of pairs) entries.push([wi, ch, ph]);
      }

      const n = entries.length;
      for (let i = 0; i < n - 1; i++) {
        if (entries[i][1] === "不" && charTone(entries[i + 1][2]) === "↘") {
          entries[i][2] = setTone(entries[i][2], "↗");
        }
      }
      for (let i = 0; i < n - 1; i++) {
        if (entries[i][1] === "一") {
          const w = words[entries[i][0]];
          if (YI_KEEP_FIRST.has(w)) continue;
          const nxtT = charTone(entries[i + 1][2]);
          if (nxtT === "↘") entries[i][2] = setTone(entries[i][2], "↗");
          else if (nxtT === "→" || nxtT === "↗" || nxtT === "↓") {
            entries[i][2] = setTone(entries[i][2], "↘");
          }
        }
      }
      let i = 0;
      while (i < n) {
        if (charTone(entries[i][2]) !== "↓") {
          i += 1;
          continue;
        }
        let j = i;
        while (j < n && charTone(entries[j][2]) === "↓") j += 1;
        const runLen = j - i;
        if (runLen === 2) {
          entries[i][2] = setTone(entries[i][2], "↗");
        } else if (runLen >= 3) {
          for (let k = i; k < j - 1; k++) {
            if (runLen === 3 && k === i && entries[i][0] !== entries[i + 1][0] && entries[i + 1][0] === entries[i + 2][0]) {
              continue;
            }
            if (
              runLen >= 4 && k > i && k + 2 < j &&
              entries[k][0] !== entries[k + 1][0] &&
              entries[k][0] === entries[k - 1][0] &&
              entries[k + 1][0] === entries[k + 2][0]
            ) {
              continue;
            }
            entries[k][2] = setTone(entries[k][2], "↗");
          }
        }
        i = j;
      }
      for (const [, ch, ph] of entries) units.push([ch, ph]);
    }
    return units;
  }

  phonemes(rawText) {
    const text = normalizeZhNumbers(rawText.trim().replace(/\s+/g, " "));
    if (!text) return "";
    if (!CJK_RE.test(text)) {
      return this._enSentenceIpa(text);
    }
    const units = [];
    let pos = 0;
    LATIN_RE.lastIndex = 0;
    let m;
    while ((m = LATIN_RE.exec(text)) !== null) {
      if (m.index > pos) units.push(...this._zhSandhiTokens(text.slice(pos, m.index)));
      let span = m[0];
      let tail = "";
      while (span && (span.endsWith(".") || span.endsWith("-"))) {
        tail = span.slice(-1) + tail;
        span = span.slice(0, -1);
      }
      for (const tok of span.split(/\s+/).filter(Boolean)) {
        const up = tok.toUpperCase();
        const mAlnum = tok.match(ALNUM_SPLIT_RE);
        let ipa;
        if (TECH_IPA[up]) ipa = TECH_IPA[up];
        else if (mAlnum) ipa = this._alnumIpa(mAlnum[1].toUpperCase(), mAlnum[2]);
        else if (isLetterAcronym(tok)) ipa = joinCompactEn([...tok].map((c) => EN_LETTERS[c]));
        else ipa = this._enWordIpa(tok);
        units.push([tok, ipa]);
      }
      if (tail) {
        const p = tail.replaceAll("-", " ").trim();
        if (p) units.push([p, p]);
      }
      pos = m.index + m[0].length;
    }
    if (pos < text.length) units.push(...this._zhSandhiTokens(text.slice(pos)));

    const parts = [];
    for (let idx = 0; idx < units.length; idx++) {
      const [surf, ipa] = units[idx];
      if (/^[,.\?!;:]$/.test(surf)) {
        parts.push(surf);
      } else {
        if (parts.length > 0 && !parts[parts.length - 1].endsWith(" ") && !/^[,.\?!;:]$/.test(parts[parts.length - 1])) {
          const prevLat = /[A-Za-z]/.test(units[idx - 1][0]);
          const curLat = /[A-Za-z]/.test(surf);
          if (prevLat || curLat) parts.push(" ");
        }
        parts.push(ipa);
      }
    }
    return mapPunct(parts.join(""))
      .replace(/\s+([,.?!;:])/g, "$1")
      .replace(/\s+/g, " ")
      .trim();
  }

  ids(rawText) {
    const ipa = this.phonemes(rawText);
    const out = [0];
    for (const ch of ipa) {
      if (Object.prototype.hasOwnProperty.call(this.vocab, ch)) {
        out.push(this.vocab[ch]);
      }
    }
    out.push(0);
    return { ipa, ids: out };
  }
}

// Reuse the Web pronunciation exceptions when compiling the offline mobile tables.
export { TECH_IPA, EN_LETTERS, SPELL_ACRONYMS, ZH_WORD_TONE_FIX, NEUTRAL_SECOND, YI_KEEP_FIRST };
