//! Single-line entries in the front matter of `Notes.md`.

/// Sets `key: "value"`, leaving every other line of the front matter as it was.
pub fn set(front: &str, key: &str, value: &str) -> String {
    let newline = if front.contains("\r\n") { "\r\n" } else { "\n" };
    let entry = format!("{key}: \"{value}\"{newline}");
    if front.is_empty() {
        return format!("---{newline}{entry}---{newline}{newline}");
    }
    let prefix = format!("{key}:");
    let mut out = String::new();
    let mut placed = false;
    for (i, line) in front.split_inclusive('\n').enumerate() {
        if line.starts_with(&prefix) {
            if !placed {
                out.push_str(&entry);
                placed = true;
            }
            continue;
        }
        if i > 0 && line.trim_end() == "---" && !placed {
            out.push_str(&entry);
            placed = true;
        }
        out.push_str(line);
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn adds_an_entry_before_the_closing_line() {
        let front = "---\nsift: 1\ntitle: \"Weekly sync\"\ntags: [a, b]\n---\n\n";
        assert_eq!(
            set(front, "sync_id", "abc"),
            "---\nsift: 1\ntitle: \"Weekly sync\"\ntags: [a, b]\nsync_id: \"abc\"\n---\n\n"
        );
    }

    #[test]
    fn replaces_an_entry_in_place() {
        let front = "---\nsync_id: \"old\"\ntitle: \"Weekly sync\"\n---\n\n";
        assert_eq!(
            set(front, "sync_id", "new"),
            "---\nsync_id: \"new\"\ntitle: \"Weekly sync\"\n---\n\n"
        );
    }

    #[test]
    fn starts_front_matter_for_notes_that_have_none() {
        assert_eq!(set("", "sync_id", "abc"), "---\nsync_id: \"abc\"\n---\n\n");
    }

    #[test]
    fn keeps_windows_line_endings() {
        assert_eq!(
            set("---\r\nsift: 1\r\n---\r\n", "sync_id", "abc"),
            "---\r\nsift: 1\r\nsync_id: \"abc\"\r\n---\r\n"
        );
    }
}
