//! The built-in tables contain syllables, not memorized sentences.
//! Match the longest known phrase before applying contextual tone changes.
use std::{collections::HashMap, sync::LazyLock};

include!(concat!(env!("OUT_DIR"), "/constants.rs"));

type Table = HashMap<&'static str, &'static str>;
fn table(text: &'static str) -> Table {
    text.lines().filter_map(|s| s.split_once('\t')).collect()
}
static EN: LazyLock<Table> =
    LazyLock::new(|| table(include_str!(concat!(env!("OUT_DIR"), "/en.tsv"))));
static WORDS: LazyLock<Table> =
    LazyLock::new(|| table(include_str!(concat!(env!("OUT_DIR"), "/words.tsv"))));
static HAN: LazyLock<Vec<&str>> = LazyLock::new(|| {
    include_str!(concat!(env!("OUT_DIR"), "/han.txt"))
        .lines()
        .collect()
});
const DIGITS: [char; 10] = ['零', '一', '二', '三', '四', '五', '六', '七', '八', '九'];
fn han(c: char) -> bool {
    ('一'..='\u{9fff}').contains(&c)
}

fn zh_int(n: u32) -> String {
    if n < 10 {
        return DIGITS[n as usize].to_string();
    }
    for (scale, unit) in [(10000, '万'), (1000, '千'), (100, '百'), (10, '十')] {
        if n >= scale {
            let mut s = if scale == 10 && n < 20 {
                String::new()
            } else {
                zh_int(n / scale)
            };
            s.push(unit);
            let rest = n % scale;
            if rest > 0 {
                if rest < scale / 10 {
                    s.push('零');
                }
                if (10..20).contains(&rest) {
                    s.push('一');
                }
                s.push_str(&zh_int(rest));
            }
            return s;
        }
    }
    String::new()
}

fn digits(s: &str) -> String {
    s.bytes().map(|b| DIGITS[(b - b'0') as usize]).collect()
}

fn normalize(text: &str) -> String {
    let mut out = String::new();
    let mut chars = text.chars().peekable();
    let mut last = ' ';
    while let Some(c) = chars.next() {
        if c.is_ascii_digit() && !last.is_ascii_alphanumeric() {
            let mut num = c.to_string();
            while let Some(d) = chars.next_if(char::is_ascii_digit) {
                num.push(d);
            }
            let mut frac = String::new();
            if chars.peek() == Some(&'.')
                && chars.clone().nth(1).is_some_and(|d| d.is_ascii_digit())
            {
                chars.next();
                while let Some(d) = chars.next_if(char::is_ascii_digit) {
                    frac.push(d);
                }
            }
            let suffix = chars.peek().copied().unwrap_or(' ');
            let mut factor = chars.clone();
            while factor.next_if(|c| c.is_whitespace()).is_some() {}
            let operator = factor.next();
            while factor.next_if(|c| c.is_whitespace()).is_some() {}
            let mult = matches!(operator, Some('x' | 'X' | '×'))
                && factor.peek().is_some_and(char::is_ascii_digit);
            if suffix.is_ascii_alphabetic() && !mult {
                out.push_str(&num);
                if !frac.is_empty() {
                    out.push('.');
                    out.push_str(&frac);
                }
            } else {
                if suffix == '%' || suffix == '％' {
                    chars.next();
                    out.push_str("百分之");
                }
                if num.len() > 8 || num.starts_with('0') || (num.len() == 4 && suffix == '年') {
                    out.push_str(&digits(&num));
                } else if let Ok(v) = num.parse() {
                    out.push_str(&zh_int(v));
                }
                if !frac.is_empty() {
                    out.push('点');
                    out.push_str(&digits(&frac));
                }
                if mult {
                    chars = factor;
                    out.push('乘');
                }
            }
            last = ' ';
        } else {
            out.push(c);
            last = c;
        }
    }
    out
}

fn tone(s: &str) -> Option<char> {
    s.chars().find(|c| "→↗↓↘".contains(*c))
}

fn chinese(mut src: &str) -> String {
    let mut units = Vec::new();
    while !src.is_empty() {
        // Every CJK Unified Ideograph in this table occupies three UTF-8 bytes.
        let found = (2..=MAX_WORD.min(src.len() / 3)).rev().find_map(|n| {
            let key = &src[..3 * n];
            WORDS.get(key).map(|v| (key, *v))
        });
        let (word, phones) = found.unwrap_or_else(|| {
            let ch = src.chars().next().unwrap();
            (&src[..3], HAN[ch as usize - 0x4e00])
        });
        for (c, ph) in word.chars().zip(phones.split(' ')) {
            units.push((c, ph, KEEP.contains(&word)));
        }
        src = &src[word.len()..];
    }
    let mut out = String::new();
    let mut run_end = 0;
    let mut run_start = 0;
    for (i, &(c, ph, keep)) in units.iter().enumerate() {
        // Approximate prosodic feet in long third-tone runs with pairs
        // from the right, leaving a three-syllable initial foot if needed.
        if i >= run_end && tone(ph) == Some('↓') {
            run_start = i;
            run_end = i + units[i..]
                .iter()
                .take_while(|u| tone(u.1) == Some('↓'))
                .count();
        }
        let next = units.get(i + 1).and_then(|u| tone(u.1));
        let change = match (c, tone(ph), next) {
            ('不', _, Some('↘')) => Some("↗"),
            ('一', _, Some('↘')) if !keep => Some("↗"),
            ('一', _, Some('→' | '↗' | '↓')) if !keep => Some("↘"),
            (_, Some('↓'), Some('↓')) if i > run_start && (run_end - i) % 2 == 1 => None,
            (_, Some('↓'), Some('↓')) => Some("↗"),
            _ => None,
        };
        if let (Some(old), Some(new)) = (tone(ph), change) {
            out.push_str(&ph.replace(old, new));
        } else {
            out.push_str(ph);
        }
    }
    out
}

fn spell(upper: &str) -> String {
    let mut out = String::new();
    for b in upper.bytes().filter(u8::is_ascii_uppercase) {
        let ph = LETTERS[(b - b'A') as usize];
        if out.is_empty() {
            out.push_str(ph);
        } else {
            out.push_str(&ph.replace('ˈ', "ˌ"));
        }
    }
    out
}

fn en_number(n: u32) -> String {
    const ONES: [&str; 20] = [
        "zero",
        "one",
        "two",
        "three",
        "four",
        "five",
        "six",
        "seven",
        "eight",
        "nine",
        "ten",
        "eleven",
        "twelve",
        "thirteen",
        "fourteen",
        "fifteen",
        "sixteen",
        "seventeen",
        "eighteen",
        "nineteen",
    ];
    const TENS: [&str; 10] = [
        "", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety",
    ];
    if n < 20 {
        return english(ONES[n as usize]);
    }
    let (mut first, rest) = if n < 100 {
        (english(TENS[(n / 10) as usize]), n % 10)
    } else if n < 1000 {
        (
            format!("{} {}", en_number(n / 100), english("hundred")),
            n % 100,
        )
    } else {
        (
            format!("{} {}", en_number(n / 1000), english("thousand")),
            n % 1000,
        )
    };
    if rest != 0 {
        first.push(' ');
        first.push_str(&en_number(rest));
    }
    first
}

fn english(word: &str) -> String {
    let upper = word.to_ascii_uppercase();
    if let Some(ph) = EN.get(upper.as_str()) {
        return (*ph).into();
    }
    if word.contains('-') {
        return word
            .split('-')
            .filter(|s| !s.is_empty())
            .map(english)
            .collect::<Vec<_>>()
            .join(" ");
    }
    if let Some(i) = word.find(|c: char| c.is_ascii_digit()) {
        let (prefix, num) = word.split_at(i);
        if num.bytes().all(|b| b.is_ascii_digit())
            && prefix.bytes().all(|b| b.is_ascii_alphabetic())
        {
            let spoken = match num.parse::<u32>() {
                Ok(n) if n < 1_000_000 => en_number(n),
                _ => num
                    .bytes()
                    .map(|d| en_number((d - b'0') as u32))
                    .collect::<Vec<_>>()
                    .join(" "),
            };
            if prefix.is_empty() {
                return spoken;
            }
            let name = if prefix.len() == 1 {
                spell(&prefix.to_ascii_uppercase())
            } else {
                english(prefix)
            };
            return format!("{} {}", name, spoken.replace('T', "t"));
        }
    }
    if (2..=5).contains(&word.len())
        && word.bytes().all(|b| b.is_ascii_uppercase())
        && (SPELL.contains(&word) || !word.contains(['A', 'E', 'I', 'O', 'U']))
    {
        return spell(word);
    }
    let lower = word.to_ascii_lowercase();
    if let Some(ph) = EN.get(lower.as_str()) {
        return (*ph).into();
    }
    for (suffix, ending) in [("ing", "ɪŋ"), ("ed", "d"), ("s", "z")] {
        if let Some(base) = lower.strip_suffix(suffix).filter(|s| s.len() > 2)
            && let Some(ph) = EN.get(base)
        {
            return format!("{ph}{ending}");
        }
    }
    let mut s = lower.as_str();
    let mut out = String::new();
    while !s.is_empty() {
        if let Some(&(part, ph)) = [
            ("tion", "ʃᵊn"),
            ("sion", "ʒᵊn"),
            ("ch", "ʧ"),
            ("sh", "ʃ"),
            ("th", "θ"),
            ("ph", "f"),
            ("ng", "ŋ"),
            ("qu", "kw"),
            ("ck", "k"),
            ("ee", "i"),
            ("oo", "u"),
            ("ai", "A"),
            ("ay", "A"),
            ("ea", "i"),
            ("ou", "W"),
            ("ow", "O"),
            ("oi", "Y"),
            ("oy", "Y"),
            ("ar", "ɑɹ"),
            ("er", "ɚ"),
            ("ir", "ɜɹ"),
            ("or", "ɔɹ"),
            ("ur", "ɜɹ"),
        ]
        .iter()
        .find(|(pat, _)| s.starts_with(*pat))
        {
            out.push_str(ph);
            s = &s[part.len()..];
        } else {
            let b = s.as_bytes()[0];
            if b.is_ascii_lowercase() {
                out.push_str(
                    [
                        "æ", "b", "k", "d", "ɛ", "f", "ɡ", "h", "ɪ", "ʤ", "k", "l", "m", "n", "ɑ",
                        "p", "k", "ɹ", "s", "t", "ʌ", "v", "w", "ks", "j", "z",
                    ][(b - b'a') as usize],
                );
            }
            s = &s[1..];
        }
    }
    out
}

fn punctuation(c: char) -> Option<char> {
    Some(match c {
        '，' | '、' | '—' | '–' => ',',
        '。' | '…' => '.',
        '！' => '!',
        '？' => '?',
        '；' => ';',
        '：' => ':',
        '（' => '(',
        '）' => ')',
        '《' => '“',
        '》' => '”',
        ',' | '.' | '!' | '?' | ';' | ':' | '(' | ')' | '“' | '”' | '"' => c,
        _ => return None,
    })
}

pub(crate) fn phonemes(text: &str) -> String {
    if text.contains("[/img]") || !text.chars().any(|c| han(c) || c.is_ascii_alphanumeric()) {
        return String::new();
    }
    let mixed = text.chars().any(han);
    let cleaned = text.replace('’', "'");
    let normalized = if mixed { normalize(&cleaned) } else { cleaned };
    let mut s = normalized.as_str();
    let mut out = String::new();
    let mut prev_en = false;
    while let Some(c) = s.chars().next() {
        let is_en = c.is_ascii_alphanumeric();
        if !is_en && !han(c) {
            if let Some(p) = punctuation(c) {
                out.push(p);
                prev_en = false;
            }
            s = &s[c.len_utf8()..];
            continue;
        }
        let end = if is_en {
            s.find(|ch: char| !ch.is_ascii_alphanumeric() && ch != '\'' && ch != '-')
        } else {
            s.find(|ch| !han(ch))
        }
        .unwrap_or(s.len());
        let (unit, rest) = s.split_at(end);
        if !out.is_empty()
            && (prev_en || is_en)
            && (!mixed || !out.ends_with([',', '.', '!', '?', ':', ';']))
        {
            out.push(' ');
        }
        if is_en {
            out.push_str(&english(unit));
        } else {
            out.push_str(&chinese(unit));
        }
        prev_en = is_en;
        s = rest;
    }
    out
}

pub(crate) fn ids(ipa: &str) -> Vec<u32> {
    std::iter::once(0)
        .chain(ipa.chars().filter_map(token))
        .chain(std::iter::once(0))
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn web_vectors() {
        for line in include_str!("../tests/g2p.tsv").lines() {
            let mut fields = line.split('\t').skip(1);
            let text = fields.next().unwrap();
            let ipa = phonemes(text);
            assert_eq!(ipa, fields.next().unwrap(), "{text}");
            assert_eq!(
                ids(&ipa),
                fields
                    .next()
                    .unwrap()
                    .split_whitespace()
                    .map(|s| s.parse::<u32>().unwrap())
                    .collect::<Vec<_>>()
            );
        }
    }
    #[test]
    fn mixed_and_skipped() {
        assert_eq!(phonemes("大小 4 x 4"), phonemes("大小四乘四"));
        assert_eq!(
            phonemes("大小 4×4，12.5%"),
            phonemes("大小四乘四，百分之十二点五")
        );
        assert!(phonemes("利用 Chotu-TTS 和 ONNX Runtime 优化。").contains("ʧˈOtu tˈitˌiˌɛs"));
        assert!(phonemes("The quick brown fox jumps over the lazy dog.").ends_with('.'));
        for text in ["😀", "！", "[img]url[/img]", "  "] {
            assert!(phonemes(text).is_empty());
        }
    }
}
