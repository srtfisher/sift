//! Finds someone's name in what they or their company put on screen, as in
//! "Shah, Priya (she/her) | Acme".

use crate::people::is_email;

const PRONOUNS: &[&str] = &[
    "she", "her", "hers", "he", "him", "his", "they", "them", "their", "theirs", "ze", "zie",
    "zir", "hir", "xe", "xem", "ey", "em", "fae", "faer", "it", "its", "any", "all", "ella",
    "elle", "él", "elles", "il", "lui", "sie", "ihr", "er", "ihm", "pronouns",
];
const TITLES: &[&str] = &["mr", "mrs", "ms", "mx", "dr", "prof", "professor"];
const GENERATIONS: &[&str] = &["jr", "sr", "ii", "iii", "iv"];
const CREDENTIALS: &[&str] = &[
    "PHD", "MD", "DO", "JD", "MBA", "MA", "MS", "MSC", "MPH", "MSW", "MFA", "BA", "BS", "BSC",
    "EDD", "DDS", "DVM", "RN", "NP", "ESQ", "CPA", "CFA", "CFP", "PE", "PMP", "CSM", "CISSP",
    "LCSW", "SHRM-CP", "SHRM-SCP",
];
const ROLES: &[&str] = &[
    "inc",
    "llc",
    "ltd",
    "gmbh",
    "corp",
    "corporation",
    "company",
    "co",
    "group",
    "agency",
    "team",
    "ceo",
    "cto",
    "cfo",
    "coo",
    "cmo",
    "cpo",
    "vp",
    "svp",
    "evp",
    "founder",
    "cofounder",
    "co-founder",
    "president",
    "chair",
    "director",
    "head",
    "manager",
    "lead",
    "engineer",
    "developer",
    "designer",
    "analyst",
    "consultant",
    "producer",
    "editor",
    "host",
    "co-host",
    "guest",
    "external",
    "contractor",
    "intern",
    "me",
];
const DEVICES: &[&str] = &["iphone", "ipad", "macbook", "android"];
const OWNED_DEVICES: &[&str] =
    &["mac", "imac", "pc", "laptop", "computer", "phone", "desktop", "galaxy", "pixel", "tablet"];
const PARTICLES: &[&str] = &[
    "van", "von", "de", "del", "della", "der", "den", "di", "da", "dos", "du", "la", "le", "el",
    "al", "bin", "ibn", "ben", "st", "st.", "san", "ter", "ten", "mac",
];
const ENDS_A_NAME: &[&str] = &[
    "-", "–", "―", "~", "·", ":", ";", "::", "*", "+", "=", ">", ">>", "\\", "@", "at", "from",
    "via", "with", "w/", "c/o",
];

/// Leaves out companies, pronouns, job titles, degrees, devices and emoji, and puts "Last, First"
/// in order. What it can't be sure of stays, because a cluttered name is better than a wrong one.
#[uniffi::export]
pub fn plain_name(name: &str) -> String {
    let given = name.split_whitespace().collect::<Vec<_>>().join(" ");
    if is_email(&given) {
        return given;
    }
    let text = without_brackets(&without_symbols(&given)).replace(" / ", "/").replace('，', ",");
    text.split(['|', '｜', '¦', '•', '—'])
        .flat_map(|piece| piece.split("//"))
        .flat_map(pieces)
        .map(|words| in_order(&words.join(" ")))
        .find(|name| !name.is_empty())
        .unwrap_or(given)
}

fn without_symbols(text: &str) -> String {
    let mut after_symbol = false;
    text.chars()
        .map(|c| {
            let is_joiner = matches!(c, '\u{200D}' | '\u{FE0F}' | '\u{20E3}');
            let is_symbol = matches!(c, '©' | '®' | '™' | '\u{2190}'..='\u{2BFF}' | '\u{1F000}'..='\u{1FAFF}')
                || is_joiner && after_symbol;
            after_symbol = is_symbol;
            if is_symbol { ' ' } else { c }
        })
        .collect()
}

/// Keeps only a nickname in the middle of a name, as in "Robert (Bob) Smith".
fn without_brackets(text: &str) -> String {
    let mut out = String::new();
    let mut rest = text;
    while let Some(start) = rest.find(['(', '[', '{']) {
        out.push_str(&rest[..start]);
        let inside = &rest[start + 1..];
        let end = inside.find([')', ']', '}']).unwrap_or(inside.len());
        let after = inside.get(end + 1..).unwrap_or_default();
        let word = &inside[..end];
        let is_nickname = !out.trim().is_empty()
            && after.trim_start().starts_with(char::is_alphabetic)
            && !word.is_empty()
            && word.chars().all(char::is_alphabetic)
            && !listed(PRONOUNS, word)
            && !listed(ROLES, word);
        out.push_str(&if is_nickname { format!(" ({word}) ") } else { " ".to_owned() });
        rest = after;
    }
    out + rest
}

/// Splits where a separate word or a loose dash ends the name.
fn pieces(text: &str) -> Vec<Vec<&str>> {
    let mut pieces = vec![Vec::new()];
    for word in text.split_whitespace() {
        if ENDS_A_NAME.contains(&word) {
            pieces.push(Vec::new());
            continue;
        }
        if word.starts_with(['-', '–', '@', '~']) {
            pieces.push(Vec::new());
        }
        let bare =
            word.trim_start_matches(['-', '–', '@', '~']).trim_end_matches(['-', '–', ':', ';']);
        let last = pieces.last_mut().expect("there is always one");
        if !bare.is_empty() {
            last.push(bare);
        }
        if word.ends_with(['-', '–', ':', ';']) {
            pieces.push(Vec::new());
        }
    }
    pieces
}

fn in_order(text: &str) -> String {
    let mut parts: Vec<Vec<&str>> = Vec::new();
    let mut generation = None;
    for part in text.split(',') {
        let words = own_words(part);
        let is_first = parts.is_empty();
        match words.as_slice() {
            [] => {}
            [word] if !is_first && listed(GENERATIONS, word) => generation = Some(*word),
            [word] if !is_first && PRONOUNS.contains(word) => {}
            words if !is_first && words.iter().all(|w| is_credential(w)) => {}
            words if !is_first && words.iter().any(|w| listed(ROLES, w)) => {}
            _ => parts.push(words),
        }
    }
    let mut words = match parts.as_slice() {
        [] => return String::new(),
        [name] => name.clone(),
        [last, first, ..] if is_surname(last) && is_first_name(first) => {
            [first.as_slice(), last.as_slice()].concat()
        }
        _ => return parts.iter().map(|p| p.join(" ")).collect::<Vec<_>>().join(", "),
    };
    if words.len() > 2 && listed(TITLES, words[0]) {
        words.remove(0);
    }
    words.extend(generation);
    words.join(" ")
}

/// The words of a name, without pronouns, degrees, a device or a company after a slash.
fn own_words(text: &str) -> Vec<&str> {
    let mut words: Vec<&str> = text
        .split_whitespace()
        .filter(|word| !(word.contains('/') && word.split('/').all(|p| listed(PRONOUNS, p))))
        .collect();
    let pronouns = words.iter().rev().take_while(|w| listed(PRONOUNS, w)).count();
    if pronouns > 1 {
        words.truncate(words.len() - pronouns);
    }
    if let Some(at) = words.iter().skip(1).position(|w| listed(DEVICES, w)) {
        words.truncate(at + 1);
    }
    let owner = |word: &str| word.ends_with("'s") || word.ends_with("’s");
    if words.windows(2).any(|w| owner(w[0]) && listed(OWNED_DEVICES, w[1])) {
        let at = words.iter().position(|w| owner(w)).unwrap_or_default();
        words.truncate(at + 1);
    }
    if text.split_whitespace().count() > words.len()
        && let Some(last) = words.last_mut()
    {
        *last = last.trim_end_matches("'s").trim_end_matches("’s");
    }
    if words.len() > 1
        && let Some((name, _)) = words.last().and_then(|w| w.split_once('/'))
        && !name.is_empty()
    {
        *words.last_mut().expect("it has words") = name;
    }
    let is_shouted = |words: &[&str]| !words.iter().any(|w| w.contains(char::is_lowercase));
    while words.len() > 2
        && is_credential(words[words.len() - 1])
        && !is_shouted(&words[..words.len() - 1])
    {
        words.pop();
    }
    words
}

fn is_surname(words: &[&str]) -> bool {
    let names = words.iter().filter(|w| !listed(GENERATIONS, w)).count();
    names == 1 || listed(PARTICLES, words[0])
}

fn is_first_name(words: &[&str]) -> bool {
    words.len() <= 3 && !words.iter().any(|w| w.contains(char::is_numeric))
}

/// Short ones are also names, as in "Ma" and "Do", so those have to be in capitals.
fn is_credential(word: &str) -> bool {
    let word = word.replace('.', "");
    CREDENTIALS.contains(&word.to_uppercase().as_str())
        && (word.len() > 2 || !word.contains(char::is_lowercase))
}

fn listed(list: &[&str], word: &str) -> bool {
    let word = word.trim_matches(['.', ':']).to_lowercase();
    list.contains(&word.as_str())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn leaves_only_the_name() {
        for name in [
            "Priya Shah | Acme",
            "Priya Shah|Acme",
            "Priya Shah • Acme",
            "Priya Shah · Acme",
            "Priya Shah - Acme Inc.",
            "Priya Shah – Acme",
            "Priya Shah—Acme",
            "Priya Shah- Acme",
            "Priya Shah -Acme",
            "Priya Shah: Acme",
            "Priya Shah // Acme",
            "Priya Shah / Acme",
            "Priya Shah/Acme",
            "Priya Shah @ Acme",
            "Priya Shah @Acme",
            "Priya Shah at Acme",
            "Priya Shah from Acme",
            "Priya Shah (Acme)",
            "Priya Shah [Acme]",
            "[Acme] Priya Shah",
            "Priya Shah (She/Her)",
            "Priya Shah(she/her/hers) | Acme",
            "Priya Shah | Acme (she/her)",
            "Priya Shah (she / they)",
            "Priya Shah (she, her)",
            "Priya Shah (she/her",
            "Priya Shah [they]",
            "Priya Shah, she/her",
            "Priya Shah - she/her",
            "Priya Shah she/her",
            "Priya Shah she / her",
            "Priya Shah She Her",
            "She/Her | Priya Shah",
            "Priya Shah (ella)",
            "Priya Shah (Host, me)",
            "Priya Shah (External)",
            "Priya Shah, CEO",
            "Priya Shah, Head of Product",
            "Priya Shah, Acme Inc.",
            "Priya Shah, PhD",
            "Priya Shah, Ph.D., MBA",
            "Priya Shah MD",
            "Dr. Priya Shah",
            "Priya Shah's iPhone",
            "Priya Shah’s MacBook Pro",
            "Priya Shah's Laptop",
            "Priya Shah iPad",
            "👋 Priya Shah 🏳️‍🌈",
            " Priya  Shah ",
            "Shah, Priya",
            "Shah,Priya",
            "Shah, Priya (she/her) | Acme",
            "Shah, Priya - Acme",
            "Shah, Priya, PhD",
            "Shah, Priya, Acme",
            "Shah (Acme), Priya",
            "Shah, Dr. Priya",
        ] {
            assert_eq!(plain_name(name), "Priya Shah", "{name}");
        }
    }

    #[test]
    fn puts_longer_surnames_and_generations_in_order() {
        for (name, plain) in [
            ("van der Berg, Jo", "Jo van der Berg"),
            ("O'Neil-Smith, Al B.", "Al B. O'Neil-Smith"),
            ("Smith, John, Jr.", "John Smith Jr."),
            ("Smith Jr., John", "John Smith Jr."),
            ("John Smith, III", "John Smith III"),
        ] {
            assert_eq!(plain_name(name), plain);
        }
    }

    #[test]
    fn leaves_real_names_alone() {
        for name in [
            "Priya",
            "Robert (Bob) Smith",
            "Anne-Marie O'Neil",
            "Yo-Yo Ma",
            "Kim Van Do",
            "TRAN VAN DO",
            "Mai Her",
            "Dr. Shah",
            "Martin Luther King Jr.",
            "Garcia Lopez, Maria",
            "Boardroom, Floor 4",
            "Priya Shah/Jo Park",
            "Priya & Jo",
            "प्रिया शर्मा",
            "山田太郎",
            "iPhone",
            "+1 555 010 0100",
            "priya@acme.com",
        ] {
            assert_eq!(plain_name(name), name);
        }
        assert_eq!(plain_name(" (she/her) "), "(she/her)");
    }
}
