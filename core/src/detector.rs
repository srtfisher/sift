//! Decides when the owner has joined or left a call, from which apps are using the mic and speaker.

use std::collections::HashMap;

const JOIN_AFTER_MS: u64 = 3_000;
const LEAVE_AFTER_MS: u64 = 15_000;
// A call tab left open while music plays would otherwise keep a recording going forever.
const BROWSER_MIC_IDLE_LIMIT_MS: u64 = 600_000;

struct App {
    name: &'static str,
    bundle_id: &'static str,
    prefixes: &'static [&'static str],
    browser: bool,
}

const APPS: &[App] = &[
    App { name: "Zoom", bundle_id: "us.zoom.xos", prefixes: &["us.zoom"], browser: false },
    App {
        name: "Slack",
        bundle_id: "com.tinyspeck.slackmacgap",
        prefixes: &["com.tinyspeck.slackmacgap"],
        browser: false,
    },
    App {
        name: "Teams",
        bundle_id: "com.microsoft.teams2",
        prefixes: &["com.microsoft.teams"],
        browser: false,
    },
    // FaceTime calls use the mic through a system daemon.
    App {
        name: "FaceTime",
        bundle_id: "com.apple.FaceTime",
        prefixes: &["com.apple.FaceTime", "com.apple.avconferenced"],
        browser: false,
    },
    App {
        name: "Chrome",
        bundle_id: "com.google.Chrome",
        prefixes: &["com.google.Chrome"],
        browser: true,
    },
    // Safari plays and records through WebKit's shared GPU process, not under its own bundle ID.
    App {
        name: "Safari",
        bundle_id: "com.apple.Safari",
        prefixes: &["com.apple.Safari", "com.apple.WebKit"],
        browser: true,
    },
    App {
        name: "Arc",
        bundle_id: "company.thebrowser.Browser",
        prefixes: &["company.thebrowser"],
        browser: true,
    },
    App {
        name: "Edge",
        bundle_id: "com.microsoft.edgemac",
        prefixes: &["com.microsoft.edgemac"],
        browser: true,
    },
    App {
        name: "Brave",
        bundle_id: "com.brave.Browser",
        prefixes: &["com.brave.Browser"],
        browser: true,
    },
];

impl App {
    fn owns(&self, bundle_id: &str) -> bool {
        self.prefixes.iter().any(|prefix| {
            bundle_id.strip_prefix(prefix).is_some_and(|rest| {
                rest.is_empty() || rest.starts_with('.') || rest.starts_with(char::is_numeric)
            })
        })
    }
}

pub fn browsers() -> Vec<String> {
    APPS.iter().filter(|app| app.browser).map(|app| app.bundle_id.to_owned()).collect()
}

#[derive(Debug, Clone, uniffi::Record)]
pub struct AudioProcess {
    pub bundle_id: String,
    pub input: bool,
    pub output: bool,
}

#[derive(Debug, Clone, uniffi::Record)]
pub struct BrowserTabs {
    pub bundle_id: String,
    pub urls: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum DetectorEvent {
    Joined { app: String },
    Left { app: String },
}

enum Call {
    Joining { since: u64 },
    Joined { last_active: u64, last_input: u64, page: Option<String> },
}

#[derive(Default)]
pub struct Detector {
    calls: HashMap<&'static str, Call>,
}

impl Detector {
    /// Bundle IDs of the browsers whose tabs must be read before calling `observe`.
    pub fn browsers_to_check(&self, processes: &[AudioProcess]) -> Vec<String> {
        APPS.iter()
            .filter(|app| app.browser)
            .filter(|app| {
                let joined = matches!(self.calls.get(app.name), Some(Call::Joined { .. }));
                processes
                    .iter()
                    .any(|p| app.owns(&p.bundle_id) && (p.input || (joined && p.output)))
            })
            .map(|app| app.bundle_id.to_owned())
            .collect()
    }

    pub fn observe(
        &mut self,
        processes: &[AudioProcess],
        tabs: &[BrowserTabs],
        now_ms: u64,
    ) -> Vec<DetectorEvent> {
        let mut events = Vec::new();
        for app in APPS {
            let pages: Vec<String> = tabs
                .iter()
                .filter(|t| t.bundle_id == app.bundle_id)
                .flat_map(|t| t.urls.iter().filter_map(|u| call_page(u)))
                .collect();
            let on_call_page = match self.calls.get(app.name) {
                _ if !app.browser => true,
                Some(Call::Joined { page: Some(page), .. }) => pages.contains(page),
                _ => !pages.is_empty(),
            };
            let mut owned = processes.iter().filter(|p| app.owns(&p.bundle_id));
            let (input, output) =
                owned.by_ref().fold((false, false), |(i, o), p| (i || p.input, o || p.output));
            let input = input && on_call_page;
            let active = input || (output && on_call_page);

            match self.calls.get_mut(app.name) {
                None if input => {
                    self.calls.insert(app.name, Call::Joining { since: now_ms });
                }
                None => {}
                Some(Call::Joining { since }) => {
                    if !input {
                        self.calls.remove(app.name);
                    } else if now_ms.saturating_sub(*since) >= JOIN_AFTER_MS {
                        self.calls.insert(
                            app.name,
                            Call::Joined {
                                last_active: now_ms,
                                last_input: now_ms,
                                page: best_page(pages),
                            },
                        );
                        events.push(DetectorEvent::Joined { app: app.name.to_owned() });
                    }
                }
                Some(Call::Joined { last_active, last_input, .. }) => {
                    if input {
                        *last_input = now_ms;
                    }
                    let mic_abandoned = app.browser
                        && now_ms.saturating_sub(*last_input) >= BROWSER_MIC_IDLE_LIMIT_MS;
                    if active && !mic_abandoned {
                        *last_active = now_ms;
                    } else if mic_abandoned || now_ms.saturating_sub(*last_active) >= LEAVE_AFTER_MS
                    {
                        self.calls.remove(app.name);
                        events.push(DetectorEvent::Left { app: app.name.to_owned() });
                    }
                }
            }
        }
        events
    }
}

/// Slack and Teams tabs are often open without a call, so any other call page is a better match.
fn best_page(mut pages: Vec<String>) -> Option<String> {
    pages.sort_by_key(|p| p.contains("slack.com") || p.contains("teams."));
    pages.into_iter().next()
}

/// Identifies the call a URL belongs to, ignoring parts that change during the call.
fn call_page(url: &str) -> Option<String> {
    let rest = url.strip_prefix("https://")?;
    let (host, path) = rest.split_once('/').unwrap_or((rest, ""));
    let path = path.split(['?', '#']).next().unwrap_or_default();
    let segments = |n: usize| path.split('/').take(n).collect::<Vec<_>>().join("/");
    let page = |path: &str| Some(format!("{host}/{path}"));
    match host {
        "meet.google.com" if is_meet_code(path) || path.starts_with("lookup/") => page(path),
        "teams.microsoft.com" | "teams.live.com" | "teams.cloud.microsoft" => page(""),
        "app.slack.com" if path.starts_with("client/") => page(&segments(2)),
        _ if (host == "zoom.us" || host.ends_with(".zoom.us"))
            && (path.starts_with("wc/") || path.starts_with("j/")) =>
        {
            page(&segments(2))
        }
        _ => None,
    }
}

fn is_meet_code(path: &str) -> bool {
    let parts: Vec<&str> = path.trim_end_matches('/').split('-').collect();
    parts.iter().map(|p| p.len()).eq([3, 4, 3])
        && parts.iter().all(|p| p.bytes().all(|b| b.is_ascii_lowercase()))
}

#[cfg(test)]
mod tests {
    use super::*;

    const MEET: &str = "https://meet.google.com/abc-defg-hij?authuser=0";

    fn process(bundle_id: &str, input: bool, output: bool) -> AudioProcess {
        AudioProcess { bundle_id: bundle_id.into(), input, output }
    }

    fn chrome(url: &str) -> Vec<BrowserTabs> {
        vec![BrowserTabs {
            bundle_id: "com.google.Chrome".into(),
            urls: vec!["https://example.com".into(), url.into()],
        }]
    }

    fn joined(app: &str) -> Vec<DetectorEvent> {
        vec![DetectorEvent::Joined { app: app.into() }]
    }

    fn left(app: &str) -> Vec<DetectorEvent> {
        vec![DetectorEvent::Left { app: app.into() }]
    }

    fn in_zoom() -> Detector {
        let mut d = Detector::default();
        let zoom = [process("us.zoom.xos", true, true)];
        d.observe(&zoom, &[], 0);
        assert_eq!(d.observe(&zoom, &[], 3_000), joined("Zoom"));
        d
    }

    #[test]
    fn joins_after_three_seconds_of_mic_use() {
        let mut d = Detector::default();
        let zoom = [process("us.zoom.xos", true, false)];
        assert!(d.observe(&zoom, &[], 0).is_empty());
        assert!(d.observe(&zoom, &[], 2_999).is_empty());
        assert_eq!(d.observe(&zoom, &[], 3_000), joined("Zoom"));
    }

    #[test]
    fn a_short_mic_blip_does_not_join() {
        let mut d = Detector::default();
        let zoom = [process("us.zoom.xos", true, false)];
        d.observe(&zoom, &[], 0);
        d.observe(&[], &[], 2_000);
        assert!(d.observe(&zoom, &[], 4_000).is_empty());
    }

    #[test]
    fn playing_sound_alone_never_joins() {
        let mut d = Detector::default();
        let slack = [process("com.tinyspeck.slackmacgap.helper", false, true)];
        assert!(d.observe(&slack, &[], 0).is_empty());
        assert!(d.observe(&slack, &[], 60_000).is_empty());
    }

    #[test]
    fn an_ongoing_call_is_announced_once() {
        let mut d = in_zoom();
        let zoom = [process("us.zoom.xos", true, true)];
        for now in (4_000..600_000).step_by(2_000) {
            assert!(d.observe(&zoom, &[], now).is_empty());
        }
    }

    #[test]
    fn muted_with_the_mic_released_is_still_on_the_call() {
        let mut d = in_zoom();
        let muted = [process("us.zoom.xos", false, true)];
        assert!(d.observe(&muted, &[], 60_000).is_empty());
        assert!(d.observe(&muted, &[], 120_000).is_empty());
    }

    #[test]
    fn leaves_after_fifteen_idle_seconds_but_not_a_brief_gap() {
        let mut d = in_zoom();
        assert!(d.observe(&[], &[], 17_999).is_empty());
        assert!(d.observe(&[process("us.zoom.xos", true, true)], &[], 18_000).is_empty());
        assert!(d.observe(&[], &[], 32_999).is_empty());
        assert_eq!(d.observe(&[], &[], 33_000), left("Zoom"));
    }

    #[test]
    fn a_browser_joins_only_on_a_call_page() {
        let helper = [process("com.google.Chrome.helper", true, true)];
        let mut d = Detector::default();
        d.observe(&helper, &chrome("https://www.google.com/search"), 0);
        assert!(d.observe(&helper, &chrome("https://www.google.com/search"), 9_000).is_empty());
        d.observe(&helper, &chrome(MEET), 10_000);
        assert_eq!(d.observe(&helper, &chrome(MEET), 13_000), joined("Chrome"));
    }

    #[test]
    fn a_browser_leaves_when_the_tab_closes_even_if_sound_plays() {
        let helper = [process("com.google.Chrome.helper", true, true)];
        let mut d = Detector::default();
        d.observe(&helper, &chrome(MEET), 0);
        d.observe(&helper, &chrome(MEET), 3_000);
        let video = [process("com.google.Chrome.helper", false, true)];
        assert_eq!(d.observe(&video, &chrome("https://youtube.com/"), 18_000), left("Chrome"));
    }

    #[test]
    fn a_call_tab_left_open_with_music_playing_eventually_ends() {
        let mut d = Detector::default();
        let call = [process("com.google.Chrome.helper", true, true)];
        d.observe(&call, &chrome(MEET), 0);
        d.observe(&call, &chrome(MEET), 3_000);
        let music = [process("com.google.Chrome.helper", false, true)];
        assert!(d.observe(&music, &chrome(MEET), 602_000).is_empty());
        assert_eq!(d.observe(&music, &chrome(MEET), 603_000), left("Chrome"));
    }

    #[test]
    fn another_apps_open_tab_does_not_keep_the_call_going() {
        let slack = "https://app.slack.com/client/T1/C1";
        let both = vec![BrowserTabs {
            bundle_id: "com.google.Chrome".into(),
            urls: vec![slack.into(), MEET.into()],
        }];
        let mut d = Detector::default();
        d.observe(&[process("com.google.Chrome.helper", true, true)], &both, 0);
        d.observe(&[process("com.google.Chrome.helper", true, true)], &both, 3_000);
        let video = [process("com.google.Chrome.helper", false, true)];
        assert_eq!(d.observe(&video, &chrome(slack), 18_000), left("Chrome"));
    }

    #[test]
    fn a_web_call_survives_its_address_changing() {
        assert_eq!(
            call_page("https://app.zoom.us/wc/12/join?x=1"),
            call_page("https://app.zoom.us/wc/12/start")
        );
    }

    #[test]
    fn facetime_is_recognized_through_its_daemon() {
        let mut d = Detector::default();
        let call = [process("com.apple.avconferenced", true, true)];
        d.observe(&call, &[], 0);
        assert_eq!(d.observe(&call, &[], 3_000), joined("FaceTime"));
    }

    #[test]
    fn tabs_are_requested_only_for_browsers_using_audio() {
        let mut d = Detector::default();
        let silent =
            [process("com.google.Chrome", false, true), process("us.zoom.xos", true, true)];
        assert!(d.browsers_to_check(&silent).is_empty());
        let safari = [process("com.apple.WebKit.GPU", true, false)];
        assert_eq!(d.browsers_to_check(&safari), ["com.apple.Safari"]);
        let helper = [process("com.google.Chrome.helper", true, true)];
        d.observe(&helper, &chrome(MEET), 0);
        d.observe(&helper, &chrome(MEET), 3_000);
        assert_eq!(d.browsers_to_check(&silent), ["com.google.Chrome"]);
    }

    #[test]
    fn two_apps_are_tracked_separately() {
        let mut d = in_zoom();
        let both = [
            process("us.zoom.xos", true, true),
            process("com.tinyspeck.slackmacgap.helper", true, true),
        ];
        d.observe(&both, &[], 10_000);
        assert_eq!(d.observe(&both, &[], 13_000), joined("Slack"));
    }

    #[test]
    fn unknown_and_lookalike_apps_are_ignored() {
        let mut d = Detector::default();
        let others =
            [process("com.apple.VoiceMemos", true, false), process("us.zoomer", true, true)];
        d.observe(&others, &[], 0);
        assert!(d.observe(&others, &[], 9_000).is_empty());
    }

    #[test]
    fn a_clock_going_backward_is_harmless() {
        let mut d = in_zoom();
        assert!(d.observe(&[], &[], 0).is_empty());
    }

    #[test]
    fn recognizes_call_pages() {
        for url in [
            MEET,
            "https://meet.google.com/lookup/standup",
            "https://app.zoom.us/wc/123/join",
            "https://acme.zoom.us/j/123?pwd=x",
            "https://teams.microsoft.com/v2/",
        ] {
            assert!(call_page(url).is_some(), "{url}");
        }
        for url in [
            "https://meet.google.com/",
            "https://meet.google.com/landing",
            "https://zoom.us/pricing",
            "https://notzoom.us/j/1",
            "https://example.com/?u=https://meet.google.com/abc-defg-hij",
            "http://meet.google.com/abc-defg-hij",
        ] {
            assert!(call_page(url).is_none(), "{url}");
        }
    }
}
