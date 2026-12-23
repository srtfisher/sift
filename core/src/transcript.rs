//! Turns timed words from the two tracks into one readable, speaker-labeled transcript.

const NEW_UTTERANCE_GAP: f64 = 1.5;
const MERGE_GAP: f64 = 10.0;
const ECHO_WINDOW: f64 = 1.5;
const ECHO_MATCH: f64 = 0.7;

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
    let mut mine = group(mic.iter().map(|w| (w, owner)));
    if on_speakers {
        mine.retain_mut(|u| {
            u.maybe_echo = overlap_with_call(u, call) >= 0.5;
            !is_echo(u, call)
        });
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

fn is_echo(mine: &Utterance, call: &[Word]) -> bool {
    let said = tokens(&mine.text);
    let heard: Vec<String> = call
        .iter()
        .filter(|w| w.end >= mine.start - ECHO_WINDOW && w.start <= mine.end + ECHO_WINDOW)
        .flat_map(|w| tokens(&w.text))
        .collect();
    let matched = longest_common_subsequence(&said, &heard) as f64;
    let needed = if said.len() < 3 { 1.0 } else { ECHO_MATCH };
    !said.is_empty() && matched / said.len() as f64 >= needed
}

fn overlap_with_call(mine: &Utterance, call: &[Word]) -> f64 {
    let shared: f64 =
        call.iter().map(|w| (w.end.min(mine.end) - w.start.max(mine.start)).max(0.0)).sum();
    shared / (mine.end - mine.start).max(0.01)
}

fn tokens(text: &str) -> Vec<String> {
    text.split_whitespace()
        .map(|t| t.chars().filter(|c| c.is_alphanumeric()).collect::<String>().to_lowercase())
        .filter(|t| !t.is_empty())
        .collect()
}

fn longest_common_subsequence(a: &[String], b: &[String]) -> usize {
    let mut row = vec![0; b.len() + 1];
    for x in a {
        let mut diagonal = 0;
        for (j, y) in b.iter().enumerate() {
            let above = row[j + 1];
            row[j + 1] = if x == y { diagonal + 1 } else { above.max(row[j]) };
            diagonal = above;
        }
    }
    row[b.len()]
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
}
