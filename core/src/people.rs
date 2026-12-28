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

impl Person {
    /// Whether `@term` in a search means this person: the start of any of their names or of their
    /// address, or their whole organization.
    pub fn answers_to(&self, term: &str) -> bool {
        let handle = person_handle(&self.name);
        let is_name = handle.starts_with(term) || handle.contains(&format!("-{term}"));
        is_name
            || self.email.as_deref().is_some_and(|email| {
                email.starts_with(term)
                    || email.split_once('@').is_some_and(|(_, domain)| domain == term)
            })
    }
}

/// A name as it is written after `@` in a search, such as `priya-shah`.
#[uniffi::export]
pub fn person_handle(name: &str) -> String {
    let words = name.split(|c: char| !c.is_alphanumeric()).filter(|word| !word.is_empty());
    words.map(str::to_lowercase).collect::<Vec<_>>().join("-")
}

/// Joins what the calendar knows about someone into the stored form.
pub fn format(name: &str, email: &str) -> Option<String> {
    let (name, email) = (clean(name), email.trim());
    match (name.is_empty() || is_email(&name), is_email(email)) {
        (true, true) => Some(email.to_owned()),
        (false, true) => Some(format!("{name} <{email}>")),
        (false, false) => Some(name),
        (true, false) => None,
    }
}

/// Leaves out what the stored form cannot hold, and extra spaces.
pub fn clean(name: &str) -> String {
    let name = name.replace(['<', '>', '"'], "");
    name.split_whitespace().collect::<Vec<_>>().join(" ")
}

pub fn is_email(text: &str) -> bool {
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
    fn answers_to_names_addresses_and_organizations() {
        let priya = Person::parse("Priya O'Shah <pos@acme.com>").unwrap();
        for term in ["priya", "pri", "shah", "priya-o-shah", "pos", "pos@acme.com", "acme.com"] {
            assert!(priya.answers_to(term), "{term}");
        }
        for term in ["riya", "acme", "cme.com", "shah-priya"] {
            assert!(!priya.answers_to(term), "{term}");
        }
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
