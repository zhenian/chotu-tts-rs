use crate::g2p;
use chotu_tts_core::ChotuStreamEngine;
use std::{
    fs::{self, File},
    io::{self, BufWriter, Seek, Write},
    path::{Path, PathBuf},
    sync::{
        Mutex,
        atomic::{AtomicU64, Ordering},
    },
};

const MODEL: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/model.ctts"));
const VOICES: [&[u8; 896]; 2] = [
    include_bytes!(concat!(env!("OUT_DIR"), "/zf_wenjing.bin")),
    include_bytes!(concat!(env!("OUT_DIR"), "/zm_zheyuan.bin")),
];

#[repr(i32)]
#[derive(Debug, PartialEq)]
pub enum Status {
    Ok = 0,
    Skipped = 1,
    Cancelled = 2,
    Invalid = 3,
    Failed = 4,
    Io = 5,
}
impl From<io::Error> for Status {
    fn from(_: io::Error) -> Self {
        Self::Io
    }
}

#[derive(Default)]
pub struct Session {
    engine: Mutex<Option<ChotuStreamEngine>>,
    pub generation: AtomicU64,
}

impl Session {
    pub fn cancel(&self) -> u64 {
        self.generation
            .fetch_add(1, Ordering::AcqRel)
            .wrapping_add(1)
    }

    pub fn synthesize(
        &self,
        epoch: u64,
        text: &str,
        voice: usize,
        path: Option<&Path>,
        mut emit: impl FnMut(&[f32]) -> bool,
    ) -> Result<Status, Status> {
        let check = || {
            if self.generation.load(Ordering::Acquire) == epoch {
                Ok(())
            } else {
                Err(Status::Cancelled)
            }
        };
        check()?;
        let raw = VOICES.get(voice).ok_or(Status::Invalid)?;
        let speaker: [f32; 224] =
            std::array::from_fn(|i| f32::from_le_bytes(raw[4 * i..4 * i + 4].try_into().unwrap()));
        // One stream owns the stateful engine. Refuse reentrant calls from a PCM callback.
        let mut locked = self.engine.try_lock().map_err(|_| Status::Failed)?;
        let mut wav = None;
        let mut produced = false;
        for sentence in text
            .split('\n')
            .filter(|line| !line.contains("[/img]"))
            .flat_map(sentences)
        {
            check()?;
            let ids = g2p::ids(&g2p::phonemes(sentence));
            if ids.len() <= 2 {
                continue;
            }
            if locked.is_none() {
                *locked = Some(ChotuStreamEngine::from_bytes(MODEL).map_err(|_| Status::Failed)?);
            }
            let engine = locked.as_mut().ok_or(Status::Failed)?;
            engine.reset();
            for pos in (0..ids.len()).step_by(8) {
                check()?;
                let pcm = engine
                    .step(
                        &ids[pos..(pos + 16).min(ids.len())],
                        &speaker,
                        8.min(ids.len() - pos),
                    )
                    .map_err(|_| Status::Failed)?;
                if pcm.iter().any(|x| !x.is_finite()) {
                    return Err(Status::Failed);
                }
                check()?;
                if !emit(&pcm) {
                    return Err(Status::Cancelled);
                }
                if let Some(dest) = path {
                    if wav.is_none() {
                        wav = Some(Wav::start(dest)?);
                    }
                    wav.as_mut().ok_or(Status::Io)?.add(&pcm)?;
                }
                produced |= !pcm.is_empty();
            }
        }
        check()?;
        if !produced {
            return Ok(Status::Skipped);
        }
        if let Some(mut writer) = wav {
            writer.finish()?;
        }
        Ok(Status::Ok)
    }
}

// Preserve short paragraph prosody. Long inputs reset at natural boundaries,
// even when a caller supplies an entire chapter without newlines.
fn sentences(mut text: &str) -> impl Iterator<Item = &str> {
    std::iter::from_fn(move || {
        if text.is_empty() {
            return None;
        }
        let (head, tail) = next_slice(text);
        text = tail;
        Some(head)
    })
}

fn next_slice(s: &str) -> (&str, &str) {
    let mut boundary = None;
    let mut space = None;
    for (i, (offset, c)) in s.char_indices().enumerate() {
        if i == 160 {
            return s.split_at(boundary.or(space).unwrap_or(offset));
        }
        if c.is_whitespace() {
            space = Some(offset + c.len_utf8());
        }
        if matches!(c, '。' | '！' | '？' | '；' | '!' | '?' | ';' | '，' | ',')
            || (c == '.' && s[offset + 1..].starts_with(char::is_whitespace))
        {
            boundary = Some(offset + c.len_utf8());
        }
    }
    (s, "")
}

struct Wav<'a> {
    file: BufWriter<File>,
    tmp: PathBuf,
    dest: &'a Path,
    size: u32,
    committed: bool,
}
impl<'a> Wav<'a> {
    fn start(dest: &'a Path) -> io::Result<Self> {
        static NEXT: AtomicU64 = AtomicU64::new(0);
        let tmp = dest.with_file_name(format!(
            ".chotu-{}-{}.part",
            std::process::id(),
            NEXT.fetch_add(1, Ordering::Relaxed)
        ));
        let mut writer = Self {
            file: BufWriter::new(File::create_new(&tmp)?),
            tmp,
            dest,
            size: 0,
            committed: false,
        };
        writer.file.write_all(&[0; 44])?;
        Ok(writer)
    }
    fn add(&mut self, pcm: &[f32]) -> io::Result<()> {
        self.size = self
            .size
            .checked_add((pcm.len() * 2) as u32)
            .filter(|&n| n <= u32::MAX - 36)
            .ok_or(io::ErrorKind::InvalidData)?;
        for &x in pcm {
            let v = (x.clamp(-1., 1.) * if x < 0. { 32768. } else { 32767. }) as i16;
            self.file.write_all(&v.to_le_bytes())?;
        }
        Ok(())
    }
    fn finish(&mut self) -> io::Result<()> {
        self.file.rewind()?;
        self.file.write_all(b"RIFF")?;
        self.file.write_all(&(self.size + 36).to_le_bytes())?;
        self.file.write_all(b"WAVEfmt ")?;
        for x in [16u32, 0x0001_0001, 24000, 48000, 0x0010_0002] {
            self.file.write_all(&x.to_le_bytes())?;
        }
        self.file.write_all(b"data")?;
        self.file.write_all(&self.size.to_le_bytes())?;
        self.file.flush()?;
        fs::rename(&self.tmp, self.dest)?;
        self.committed = true;
        Ok(())
    }
}
impl Drop for Wav<'_> {
    fn drop(&mut self) {
        if !self.committed {
            let _ = fs::remove_file(&self.tmp);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn actual_voices_reset_and_cancel() {
        let session = Session::default();
        let mut previous = Vec::new();
        let readable = include_str!("../tests/g2p.tsv")
            .lines()
            .filter(|line| !line.ends_with("\t0 0"))
            .map(|line| line.split('\t').nth(1).unwrap());
        for (i, text) in readable.enumerate() {
            for voice in 0..2 {
                let mut pcm = vec![];
                assert_eq!(
                    session.synthesize(0, text, voice, None, |c| {
                        pcm.extend_from_slice(c);
                        true
                    }),
                    Ok(Status::Ok)
                );
                assert!(pcm.iter().all(|x| x.is_finite()) && pcm.iter().any(|x| x.abs() > 0.01));
                assert_ne!(pcm, previous);
                if i == 0 {
                    let mut repeat = vec![];
                    session
                        .synthesize(0, text, voice, None, |c| {
                            repeat.extend_from_slice(c);
                            true
                        })
                        .unwrap();
                    assert_eq!(pcm, repeat);
                }
                previous = pcm;
            }
        }
        let dir = std::env::temp_dir().join(format!("chotu-test-{}", std::process::id()));
        fs::create_dir(&dir).unwrap();
        let file = dir.join("语音.wav");
        let mut chunks = 0;
        assert_eq!(
            session.synthesize(
                0,
                "重庆银行的行长正在看小说。",
                0,
                Some(&file),
                |_| {
                    chunks += 1;
                    if chunks == 2 {
                        session.cancel();
                    }
                    true
                }
            ),
            Err(Status::Cancelled)
        );
        assert_eq!(fs::read_dir(&dir).unwrap().count(), 0);
        assert_eq!(
            session.synthesize(1, "……", 0, Some(&file), |_| true),
            Ok(Status::Skipped)
        );
        assert!(!file.exists());
        assert_eq!(
            session.synthesize(1, "你好", 2, None, |_| true),
            Err(Status::Invalid)
        );
        session
            .synthesize(1, "你好", 0, Some(&file), |_| true)
            .unwrap();
        let wav = fs::read(&file).unwrap();
        assert_eq!(&wav[..4], b"RIFF");
        assert_eq!(
            u32::from_le_bytes(wav[40..44].try_into().unwrap()) as usize,
            wav.len() - 44
        );
        fs::remove_file(file).unwrap();
        fs::remove_dir(dir).unwrap();
    }
    #[test]
    fn long_text_preserves_every_character() {
        let text = "比昨天好一点。".repeat(1000);
        let mut remaining = text.as_str();
        let mut consumed = String::new();
        while !remaining.is_empty() {
            let (piece, tail) = next_slice(remaining);
            assert!(!piece.is_empty() && piece.chars().count() <= 160);
            consumed.push_str(piece);
            remaining = tail;
        }
        assert_eq!(consumed, text);
        let image = format!("[img]{}[/img]", "url".repeat(200));
        assert_eq!(
            Session::default().synthesize(0, &image, 0, None, |_| panic!("image produced PCM")),
            Ok(Status::Skipped)
        );
    }
}
