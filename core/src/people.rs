//! Attendees are stored as `Name <email>`, or just one of the two when that is all we know.

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct Person {
    pub name: String,
    pub email: Option<String>,
}

impl Person {
    pub fn parse(text: &str) -> Option<Self> {
        let text = text.trim();
        let (name, email) = match text.strip_suffix('>').and_then(|t| t.rsplit_once('<')) {
            Some((name, email)) => (name.trim().trim_matches('"'), Some(email.trim())),
            None if is_email(text) => ("", Some(text)),
            None => (text, None),
        };
        let email = email.filter(|e| is_email(e)).map(str::to_lowercase);
        let name = match (name, &email) {
            ("", Some(email)) => name_from(email),
            (name, _) if is_email(name) => name_from(name),
            (name, _) => name.to_owned(),
        };
        (!name.is_empty()).then_some(Self { name, email })
    }
}

/// Joins what the calendar knows about someone into the stored form.
pub fn format(name: &str, email: &str) -> Option<String> {
    let name: String = name.chars().filter(|c| !"<>\"".contains(*c) && !c.is_control()).collect();
    let (name, email) = (name.trim(), email.trim());
    match (name.is_empty() || is_email(name), is_email(email)) {
        (true, true) => Some(email.to_owned()),
        (false, true) => Some(format!("{name} <{email}>")),
        (false, false) => Some(name.to_owned()),
        (true, false) => None,
    }
}

fn is_email(text: &str) -> bool {
    !text.contains(char::is_whitespace)
        && text.split_once('@').is_some_and(|(user, domain)| {
            !user.is_empty() && domain.contains('.') && !domain.contains('@')
        })
}

fn name_from(email: &str) -> String {
    let user = email.split(['@', '+']).next().unwrap_or_default();
    let words = user.split(['.', '_', '-']).filter(|word| !word.is_empty()).map(|word| {
        let mut letters = word.chars();
        let first = letters.next().map(|c| c.to_uppercase().to_string()).unwrap_or_default();
        first + letters.as_str()
    });
    words.collect::<Vec<_>>().join(" ")
}

#[cfg(test)]
mod tests {
    use super::*;

    fn parse(text: &str) -> (String, Option<String>) {
        let person = Person::parse(text).unwrap();
        (person.name, person.email)
    }

    #[test]
    fn reads_names_emails_and_both() {
        let email = |e: &str| Some(e.to_owned());
        assert_eq!(parse("Priya Shah"), ("Priya Shah".into(), None));
        assert_eq!(
            parse("Priya Shah <Priya@Acme.com>"),
            ("Priya Shah".into(), email("priya@acme.com"))
        );
        assert_eq!(parse("jo.park@acme.com"), ("Jo Park".into(), email("jo.park@acme.com")));
        assert_eq!(parse("mlee+cal@acme.com").0, "Mlee");
        assert_eq!(parse("Al <not an email>"), ("Al".into(), None));
        assert!(Person::parse("  ").is_none());
    }

    #[test]
    fn stored_form_survives_awkward_calendar_data() {
        let cases = [
            (("Priya Shah", "priya@acme.com"), Some("Priya Shah <priya@acme.com>")),
            (("", "priya@acme.com"), Some("priya@acme.com")),
            (("priya@acme.com", "priya@acme.com"), Some("priya@acme.com")),
            (("Priya", ""), Some("Priya")),
            (("A <b> \"c\"", "x@y.co"), Some("A b c <x@y.co>")),
            (("", "nope"), None),
        ];
        for ((name, email), stored) in cases {
            assert_eq!(format(name, email).as_deref(), stored);
        }
    }
}
