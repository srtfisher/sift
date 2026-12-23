//! Tags live in the front matter of `Notes.md`, in the form Obsidian reads.

/// Obsidian allows letters, numbers, `_`, `-` and `/` in a tag, and needs one that isn't a number.
pub fn normalize(tag: &str) -> Option<String> {
    let words: Vec<String> = tag
        .trim()
        .trim_start_matches('#')
        .split(|c: char| !(c.is_alphanumeric() || "_-/".contains(c)))
        .filter(|word| !word.is_empty())
        .map(str::to_lowercase)
        .collect();
    let tag: String = words.join("-").chars().take(40).collect();
    let tag = tag.trim_matches(['-', '/', '_']);
    tag.chars().any(char::is_alphabetic).then(|| tag.to_owned())
}

pub fn normalize_all<'a>(tags: impl IntoIterator<Item = &'a str>) -> Vec<String> {
    let mut out: Vec<String> = Vec::new();
    for tag in tags.into_iter().filter_map(normalize) {
        if !out.contains(&tag) {
            out.push(tag);
        }
    }
    out
}

/// Replaces only the `tags` entry, leaving every other line of the front matter as it was.
pub fn set(front: &str, tags: &[String]) -> String {
    let newline = if front.contains("\r\n") { "\r\n" } else { "\n" };
    let entry = format!("tags: [{}]{newline}", tags.join(", "));
    if front.is_empty() {
        return if tags.is_empty() {
            String::new()
        } else {
            format!("---{newline}{entry}---{newline}{newline}")
        };
    }
    let mut out = String::new();
    let mut in_old_entry = false;
    let mut in_open_list = false;
    let mut placed = tags.is_empty();
    for (i, line) in front.split_inclusive('\n').enumerate() {
        let continues = line.starts_with([' ', '\t', '-']) && !line.starts_with("---");
        if in_open_list || (in_old_entry && continues) {
            in_open_list = in_open_list && !line.contains(']');
            continue;
        }
        let old_entry = line.strip_prefix("tags:");
        in_old_entry = old_entry.is_some();
        in_open_list =
            old_entry.is_some_and(|old| old.trim_start().starts_with('[') && !old.contains(']'));
        if in_old_entry || (i > 0 && line.trim_end() == "---") {
            if !placed {
                out.push_str(&entry);
                placed = true;
            }
            if in_old_entry {
                continue;
            }
        }
        out.push_str(line);
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tags(names: &[&str]) -> Vec<String> {
        names.iter().map(|n| n.to_string()).collect()
    }

    #[test]
    fn makes_tags_obsidian_can_read() {
        let cases = [
            ("#Hiring", "hiring"),
            ("  Q1 Budget! ", "q1-budget"),
            ("client/Acme Co.", "client/acme-co"),
            ("diseño", "diseño"),
        ];
        for (typed, tag) in cases {
            assert_eq!(normalize(typed).as_deref(), Some(tag));
        }
        for typed in ["", "#", "2026", "--", "🎉"] {
            assert_eq!(normalize(typed), None, "{typed}");
        }
        assert_eq!(normalize_all(["A", "#a", "b"]), ["a", "b"]);
    }

    #[test]
    fn adds_tags_without_touching_other_lines() {
        let front = "---\ntitle:   'Mine'\ncustom: 1 # note\n---\n\n";
        assert_eq!(
            set(front, &tags(&["a", "b"])),
            "---\ntitle:   'Mine'\ncustom: 1 # note\ntags: [a, b]\n---\n\n"
        );
        assert_eq!(set(front, &[]), front);
    }

    #[test]
    fn replaces_tags_written_in_any_style() {
        for old in ["tags: [x, y]\n", "tags:\n  - x\n  - y\n", "tags:\n- x\n- y\n", "tags: x\n"] {
            let front = format!("---\nid: 1\n{old}app: Zoom\n---\n\n");
            assert_eq!(
                set(&front, &tags(&["a"])),
                "---\nid: 1\ntags: [a]\napp: Zoom\n---\n\n",
                "{old}"
            );
            assert_eq!(set(&front, &[]), "---\nid: 1\napp: Zoom\n---\n\n");
        }
    }

    #[test]
    fn replaces_a_list_that_closes_on_its_own_line() {
        let front = "---\nid: 1\ntags: [\n  x,\n  y\n]\napp: Zoom\n---\n\n";
        assert_eq!(set(front, &tags(&["a"])), "---\nid: 1\ntags: [a]\napp: Zoom\n---\n\n");
        assert_eq!(set(front, &[]), "---\nid: 1\napp: Zoom\n---\n\n");
    }

    #[test]
    fn keeps_windows_line_endings_and_creates_missing_front_matter() {
        assert_eq!(
            set("---\r\nid: 1\r\n---\r\n", &tags(&["a"])),
            "---\r\nid: 1\r\ntags: [a]\r\n---\r\n"
        );
        assert_eq!(set("", &tags(&["a"])), "---\ntags: [a]\n---\n\n");
        assert_eq!(set("", &[]), "");
    }
}
