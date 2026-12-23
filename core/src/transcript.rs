//! Turns timed words from the two tracks into one readable, speaker-labeled transcript.

const NEW_UTTERANCE_GAP: f64 = 1.5;
const MERGE_GAP: f64 = 10.0;
/// Echo reaches the microphone almost at once; the rest allows for uneven word timing.
const ECHO_DELAY: f64 = 0.9;
/// Comparing takes time and memory in proportion to the square of this.
const LONGEST_STRETCH: usize = 150;

#[derive(Debug, Clone, uniffi::Record)]
pub struct Word {
    pub text: String,
    pub start: f64,
    pub end: f64,
}

#[derive(Debug, Clone, uniffi::Record)]
pub struct Turn {
    pub speaker: String,
    pub start: f64,
    pub end: f64,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Utterance {
    pub speaker: String,
    pub text: String,
    pub start: f64,
    pub end: f64,
    pub maybe_echo: bool,
}

/// `on_speakers` says whether the call was ever played aloud, where the mic could hear it.
pub fn build(
    owner: &str,
    mic: &[Word],
    call: &[Word],
    turns: &[Turn],
    on_speakers: bool,
) -> Vec<Utterance> {
    let labels = label_call_words(call, turns);
    let mut all = group(call.iter().zip(labels.iter().map(String::as_str)));
    let mic = if on_speakers { without_echo(mic, call) } else { mic.iter().collect() };
    let mut mine = group(mic.into_iter().map(|w| (w, owner)));
    if on_speakers {
        for utterance in &mut mine {
            utterance.maybe_echo = overlap_with_call(utterance, call) >= 0.5;
        }
    }
    all.extend(mine);
    all.sort_by(|a, b| a.start.total_cmp(&b.start));
    merge(all)
}

fn label_call_words(words: &[Word], turns: &[Turn]) -> Vec<String> {
    let mut order: Vec<&str> = Vec::new();
    let nearest: Vec<Option<&str>> = words
        .iter()
        .map(|w| {
            let speaker = turns
                .iter()
                .min_by(|a, b| distance(w, a).total_cmp(&distance(w, b)))
                .map(|t| t.speaker.as_str())?;
            if !order.contains(&speaker) {
                order.push(speaker);
            }
            Some(speaker)
        })
        .collect();
    nearest
        .into_iter()
        .map(|speaker| match speaker.and_then(|s| order.iter().position(|o| *o == s)) {
            Some(i) if order.len() > 1 => format!("Speaker {}", i + 1),
            _ => "Them".to_owned(),
        })
        .collect()
}

/// Negative when the word and turn overlap, so the largest overlap sorts first.
fn distance(word: &Word, turn: &Turn) -> f64 {
    word.start.max(turn.start) - word.end.min(turn.end)
}

fn group<'a>(words: impl Iterator<Item = (&'a Word, &'a str)>) -> Vec<Utterance> {
    let mut out: Vec<Utterance> = Vec::new();
    for (word, speaker) in words {
        let text = word.text.trim();
        if text.is_empty() {
            continue;
        }
        match out.last_mut() {
            Some(last) if last.speaker == speaker && word.start - last.end <= NEW_UTTERANCE_GAP => {
                last.text.push(' ');
                last.text.push_str(text);
                last.end = last.end.max(word.end);
            }
            _ => out.push(Utterance {
                speaker: speaker.to_owned(),
                text: text.to_owned(),
                start: word.start,
                end: word.end,
                maybe_echo: false,
            }),
        }
    }
    out
}

fn merge(utterances: Vec<Utterance>) -> Vec<Utterance> {
    let mut out: Vec<Utterance> = Vec::new();
    for u in utterances {
        match out.last_mut() {
            Some(last)
                if last.speaker == u.speaker
                    && last.maybe_echo == u.maybe_echo
                    && u.start - last.end <= MERGE_GAP =>
            {
                last.text.push(' ');
                last.text.push_str(&u.text);
                last.end = last.end.max(u.end);
            }
            _ => out.push(u),
        }
    }
    out
}

/// Removes the words the microphone picked up from the speakers. The recognizer often runs them
/// together with the owner's own words, so this looks for stretches that repeat the call.
fn without_echo<'a>(mic: &'a [Word], call: &[Word]) -> Vec<&'a Word> {
    let mut kept = Vec::with_capacity(mic.len());
    let mut start = 0;
    while start < mic.len() {
        let mut end = start + 1;
        while end < mic.len()
            && end - start < LONGEST_STRETCH
            && mic[end].start - mic[end - 1].end <= NEW_UTTERANCE_GAP
        {
            end += 1;
        }
        let said = &mic[start..end];
        let nearby = around(call, said[0].start, said[said.len() - 1].end);
        let echoed = echoed_words(said, nearby);
        kept.extend(said.iter().zip(echoed).filter(|(_, echoed)| !echoed).map(|(word, _)| word));
        start = end;
    }
    kept
}

/// The words close to a stretch of time. `words` must be in order.
fn around(words: &[Word], start: f64, end: f64) -> &[Word] {
    // Live drafts arrive as one long "word", so this reaches back well before `start`.
    let from = words.partition_point(|w| w.start < start - 30.0);
    let to = words.partition_point(|w| w.start <= end + ECHO_DELAY);
    &words[from..to.max(from)]
}

fn echoed_words(said: &[Word], call: &[Word]) -> Vec<bool> {
    let matched = matches_in_time(said, call);
    let mut echoed = vec![false; said.len()];
    let mut i = 0;
    while i < said.len() {
        if !matched[i] {
            i += 1;
            continue;
        }
        let (start, mut end, mut hits) = (i, i, 1);
        let mut next = i + 1;
        while next < said.len() && next - end <= 3 {
            if matched[next] {
                (end, hits) = (next, hits + 1);
            }
            next += 1;
        }
        let length = end - start + 1;
        // One or two words in common happen by chance, unless they are all that was said.
        if (hits >= 3 && hits * 5 >= length * 3) || hits == said.len() {
            echoed[start..=end].fill(true);
        }
        i = end + 1;
    }
    drop_scraps(said, call, &mut echoed);
    echoed
}

/// A misheard word or two left at the edge of an echo, while the call was still talking, is echo.
fn drop_scraps(said: &[Word], call: &[Word], echoed: &mut [bool]) {
    let mut i = 0;
    while i < said.len() {
        let start = i;
        while i < said.len() && echoed[i] == echoed[start] {
            i += 1;
        }
        let beside_echo = start > 0 || i < said.len();
        let during_call = said[start..i]
            .iter()
            .all(|word| call.iter().any(|c| c.start < word.end && c.end > word.start));
        if !echoed[start] && beside_echo && i - start <= 2 && during_call {
            echoed[start..i].fill(true);
        }
    }
}

/// Which words line up, in order, with a similar word the call said at about the same time.
fn matches_in_time(said: &[Word], call: &[Word]) -> Vec<bool> {
    let (Some(first), Some(last)) = (said.first(), said.last()) else { return Vec::new() };
    let near: Vec<&Word> = call
        .iter()
        .filter(|c| c.end >= first.start - ECHO_DELAY && c.start <= last.end + ECHO_DELAY)
        .collect();
    let mine: Vec<String> = said.iter().map(|w| tokens(&w.text).concat()).collect();
    let theirs: Vec<String> = near.iter().map(|w| tokens(&w.text).concat()).collect();
    let is_match = |i: usize, j: usize| {
        (said[i].start - near[j].start).abs() <= ECHO_DELAY && sounds_alike(&mine[i], &theirs[j])
    };
    let width = near.len() + 1;
    let mut best = vec![0u16; (said.len() + 1) * width];
    for i in (0..said.len()).rev() {
        for j in (0..near.len()).rev() {
            best[i * width + j] = if is_match(i, j) {
                best[(i + 1) * width + j + 1] + 1
            } else {
                best[(i + 1) * width + j].max(best[i * width + j + 1])
            };
        }
    }
    let mut matched = vec![false; said.len()];
    let (mut i, mut j) = (0, 0);
    while i < said.len() && j < near.len() {
        if is_match(i, j) {
            matched[i] = true;
            (i, j) = (i + 1, j + 1);
        } else if best[(i + 1) * width + j] >= best[i * width + j + 1] {
            i += 1;
        } else {
            j += 1;
        }
    }
    matched
}

/// Equal, or the same but for an ending, as in "note" and "notes".
fn sounds_alike(a: &str, b: &str) -> bool {
    let shared = a.chars().zip(b.chars()).take_while(|(a, b)| a == b).count();
    let longest = a.chars().count().max(b.chars().count());
    longest > 0 && (a == b || (shared >= 3 && longest - shared <= 2))
}

fn overlap_with_call(mine: &Utterance, call: &[Word]) -> f64 {
    let shared: f64 = around(call, mine.start, mine.end)
        .iter()
        .map(|w| (w.end.min(mine.end) - w.start.max(mine.start)).max(0.0))
        .sum();
    shared / (mine.end - mine.start).max(0.01)
}

fn tokens(text: &str) -> Vec<String> {
    text.split_whitespace()
        .map(|t| t.chars().filter(|c| c.is_alphanumeric()).collect::<String>().to_lowercase())
        .filter(|t| !t.is_empty())
        .collect()
}

pub fn render(utterances: &[Utterance]) -> String {
    let mut out = String::new();
    for u in utterances {
        let seconds = u.start.max(0.0) as u64;
        let time = match seconds / 3600 {
            0 => format!("{}:{:02}", seconds / 60, seconds % 60),
            h => format!("{h}:{:02}:{:02}", seconds / 60 % 60, seconds % 60),
        };
        let echo = if u.maybe_echo { " (may be echo)" } else { "" };
        out.push_str(&format!("**{}** {time}{echo}\n{}\n\n", u.speaker, u.text));
    }
    out
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct TranscriptLine {
    pub speaker: String,
    pub time: String,
    pub text: String,
}

/// The reverse of `render`. Leaves out anything that isn't in that form.
#[uniffi::export]
pub fn transcript_lines(transcript: &str) -> Vec<TranscriptLine> {
    let line = |block: &str| {
        let (heading, text) = block.trim_start_matches('\n').split_once('\n')?;
        let (speaker, time) = heading.strip_prefix("**")?.split_once("** ")?;
        let time = time.strip_suffix(" (may be echo)").unwrap_or(time);
        let text = text.trim_matches('\n');
        let is_line = !speaker.is_empty()
            && !time.is_empty()
            && !time.contains(char::is_whitespace)
            && !text.is_empty();
        is_line.then(|| TranscriptLine {
            speaker: speaker.into(),
            time: time.into(),
            text: text.into(),
        })
    };
    transcript.split("\n\n").filter_map(line).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn words(start: f64, text: &str) -> Vec<Word> {
        text.split(' ')
            .enumerate()
            .map(|(i, t)| {
                let start = start + i as f64 * 0.3;
                Word { text: t.into(), start, end: start + 0.25 }
            })
            .collect()
    }

    fn turn(speaker: &str, start: f64, end: f64) -> Turn {
        Turn { speaker: speaker.into(), start, end }
    }

    fn lines(utterances: &[Utterance]) -> Vec<(&str, &str)> {
        utterances.iter().map(|u| (u.speaker.as_str(), u.text.as_str())).collect()
    }

    #[test]
    fn interleaves_the_owner_with_numbered_speakers() {
        let call = [words(0.0, "hello there"), words(5.0, "hi all"), words(20.0, "back again")];
        let turns = [turn("B", 0.0, 1.0), turn("A", 4.9, 6.0), turn("B", 19.9, 21.0)];
        let out = build("Sean", &words(2.5, "good morning"), &call.concat(), &turns, false);
        assert_eq!(
            lines(&out),
            [
                ("Speaker 1", "hello there"),
                ("Sean", "good morning"),
                ("Speaker 2", "hi all"),
                ("Speaker 1", "back again")
            ]
        );
    }

    #[test]
    fn a_word_outside_every_turn_goes_to_the_nearest() {
        let turns = [turn("A", 0.0, 1.0), turn("B", 5.0, 6.0)];
        let call = [words(0.0, "one"), words(4.5, "two"), words(5.2, "three")].concat();
        let out = build("Sean", &[], &call, &turns, false);
        assert_eq!(lines(&out), [("Speaker 1", "one"), ("Speaker 2", "two three")]);
    }

    #[test]
    fn without_speaker_turns_the_other_side_is_them() {
        let out = build("Sean", &[], &words(0.0, "hello"), &[], false);
        assert_eq!(lines(&out), [("Them", "hello")]);
    }

    #[test]
    fn echo_is_dropped_even_when_misheard_slightly() {
        let call = words(0.0, "we should ship the new release on Friday morning");
        let mic = words(0.2, "we should chip the new release on friday morning");
        assert_eq!(build("Sean", &mic, &call, &[], true).len(), 1);
        assert_eq!(build("Sean", &mic, &call, &[], false).len(), 2);
    }

    #[test]
    fn echo_run_together_with_the_owners_words_is_cut_out() {
        let call = words(3.0, "Testing finished last night. I will publish the release notes");
        let mic = [
            words(1.8, "Sounds good to me."),
            words(3.1, "Testing finished last note. I will publish a release note"),
            words(6.2, "Wait, can you send them to me first?"),
        ];
        let out = build("Sean", &mic.concat(), &call, &[], true);
        let mine: Vec<_> = out.iter().filter(|u| u.speaker == "Sean").map(|u| &u.text).collect();
        assert_eq!(mine, ["Sounds good to me.", "Wait, can you send them to me first?"]);
    }

    #[test]
    fn talking_over_someone_keeps_the_owners_words() {
        let call = words(0.0, "I will call the two finalists tomorrow and book the interviews");
        let mic = [words(0.1, "I will call the two"), words(1.6, "I can join both interviews")];
        let out = build("Sean", &mic.concat(), &call, &[], true);
        let mine = out.iter().find(|u| u.speaker == "Sean").unwrap();
        assert_eq!((mine.text.as_str(), mine.maybe_echo), ("I can join both interviews", true));
    }

    #[test]
    fn repeating_what_someone_said_a_moment_later_is_not_echo() {
        let call = words(0.0, "launch on Friday morning");
        let out = build("Sean", &words(2.5, "launch on Friday morning"), &call, &[], true);
        assert_eq!(out.len(), 2);
    }

    #[test]
    fn an_hour_of_echo_is_quick_to_clean_up() {
        let line = "we should look at the payment page before the launch on Friday";
        let call: Vec<Word> = (0..720).flat_map(|i| words(f64::from(i) * 5.0, line)).collect();
        let mic: Vec<Word> = (0..720).flat_map(|i| words(f64::from(i) * 5.0 + 0.1, line)).collect();
        let started = std::time::Instant::now();
        assert!(build("Sean", &mic, &call, &[], true).iter().all(|u| u.speaker == "Them"));
        assert!(started.elapsed().as_millis() < 1_500);
    }

    #[test]
    fn a_short_reply_elsewhere_in_the_call_is_kept() {
        let call = words(0.0, "yes that works");
        let out = build("Sean", &words(8.0, "yes"), &call, &[], true);
        assert_eq!(lines(&out), [("Them", "yes that works"), ("Sean", "yes")]);
        assert!(!out[1].maybe_echo);
    }

    #[test]
    fn talking_over_someone_on_speakers_is_marked_uncertain() {
        let call = words(0.0, "the budget needs another look before we sign");
        let out = build("Sean", &words(0.5, "I can take that one"), &call, &[], true);
        let mine = out.iter().find(|u| u.speaker == "Sean").unwrap();
        assert!(mine.maybe_echo);
        assert!(render(&out).contains("**Sean** 0:00 (may be echo)\nI can take that one"));
    }

    #[test]
    fn nothing_said_gives_nothing() {
        assert!(build("Sean", &[], &[], &[], true).is_empty());
        let blank = [Word { text: "  ".into(), start: 0.0, end: 1.0 }];
        assert!(build("Sean", &blank, &[], &[], true).is_empty());
    }

    #[test]
    fn long_calls_show_hours() {
        let out = build("Sean", &words(3_725.0, "late"), &[], &[], false);
        assert!(render(&out).starts_with("**Sean** 1:02:05\n"));
    }

    #[test]
    fn a_rendered_transcript_reads_back_as_lines() {
        let said = |speaker: &str, start, maybe_echo| Utterance {
            speaker: speaker.into(),
            text: format!("{speaker} spoke"),
            start,
            end: start + 1.0,
            maybe_echo,
        };
        let text = render(&[said("Sean", 3.0, true), said("Speaker 1", 3_725.0, false)]);
        let lines = transcript_lines(&format!("{text}typed by hand\n\n**bold** words here\n"));
        let lines: Vec<_> =
            lines.iter().map(|l| (l.speaker.as_str(), l.time.as_str(), l.text.as_str())).collect();
        assert_eq!(
            lines,
            [("Sean", "0:03", "Sean spoke"), ("Speaker 1", "1:02:05", "Speaker 1 spoke")]
        );
        assert!(transcript_lines("just text").is_empty());
    }
}
