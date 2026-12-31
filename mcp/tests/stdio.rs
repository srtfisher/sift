//! Talks to the real program the way an AI app does.

use serde_json::{Value, json};
use sift_core::archive::{Archive, NewMeeting};
use std::io::{BufRead, BufReader, Write};
use std::path::Path;
use std::process::{Child, ChildStdin, ChildStdout, Command, Stdio};

struct Client {
    process: Child,
    input: Option<ChildStdin>,
    output: BufReader<ChildStdout>,
}

impl Client {
    fn start(data_dir: &Path) -> Self {
        let mut process = Command::new(env!("CARGO_BIN_EXE_sift-mcp"))
            .env("SIFT_DATA_DIR", data_dir)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()
            .unwrap();
        let input = process.stdin.take();
        let output = BufReader::new(process.stdout.take().unwrap());
        let mut client = Self { process, input, output };
        let hello = client.request(
            "initialize",
            json!({
                "protocolVersion": "2025-06-18",
                "capabilities": {},
                "clientInfo": { "name": "test", "version": "1" },
            }),
        );
        assert_eq!(hello["result"]["serverInfo"]["name"], "sift");
        client.send(json!({ "jsonrpc": "2.0", "method": "notifications/initialized" }));
        client
    }

    fn send(&mut self, message: Value) {
        writeln!(self.input.as_mut().unwrap(), "{message}").unwrap();
    }

    fn request(&mut self, method: &str, params: Value) -> Value {
        self.send(json!({ "jsonrpc": "2.0", "id": 1, "method": method, "params": params }));
        let mut line = String::new();
        self.output.read_line(&mut line).unwrap();
        serde_json::from_str(&line).unwrap()
    }

    fn call(&mut self, tool: &str, arguments: Value) -> Value {
        let reply = self.request("tools/call", json!({ "name": tool, "arguments": arguments }));
        let result = &reply["result"];
        assert_ne!(result["isError"], true, "{reply}");
        result["structuredContent"].clone()
    }

    fn fail(&mut self, tool: &str, arguments: Value) -> String {
        let reply = self.request("tools/call", json!({ "name": tool, "arguments": arguments }));
        assert_eq!(reply["result"]["isError"], true, "{reply}");
        reply["result"]["content"][0]["text"].as_str().unwrap().to_owned()
    }
}

impl Drop for Client {
    fn drop(&mut self) {
        let _ = self.process.kill();
        let _ = self.process.wait();
    }
}

fn use_notes_in(data_dir: &Path, name: &str) -> Archive {
    let notes = data_dir.join(name);
    std::fs::write(data_dir.join("config.toml"), format!("notes_dir = {notes:?}")).unwrap();
    Archive::new(&notes)
}

fn add(archive: &Archive, title: &str, day: u32, transcript: &str) -> String {
    archive
        .create(&NewMeeting {
            id: title,
            title,
            started_at: format!("2026-12-{day:02}T12:00:00Z").parse().unwrap(),
            ended_at: None,
            app: Some("Zoom"),
            attendees: &["Priya".into()],
            location: None,
            event_link: None,
            tags: &["launch".into()],
            notes: "## Decisions\n\n- Ship on Friday\n",
            transcript,
            jottings: "ask about walrus",
        })
        .unwrap()
}

#[test]
fn every_tool_is_marked_read_only() {
    let dir = tempfile::tempdir().unwrap();
    let reply = Client::start(dir.path()).request("tools/list", json!({}));
    let tools = reply["result"]["tools"].as_array().unwrap();
    let mut names: Vec<&str> = tools.iter().map(|t| t["name"].as_str().unwrap()).collect();
    names.sort();
    assert_eq!(names, ["list_tags", "read_notes", "read_transcript", "search_meetings"]);
    for tool in tools {
        assert_eq!(tool["annotations"]["readOnlyHint"], true, "{tool}");
        assert!(!tool["description"].as_str().unwrap().is_empty());
    }
}

#[test]
fn finds_and_reads_a_meeting() {
    let dir = tempfile::tempdir().unwrap();
    let archive = use_notes_in(dir.path(), "Notes");
    add(&archive, "Budget", 1, "Priya: zebra");
    let launch = add(&archive, "Launch", 10, "Priya: hello");
    let mut client = Client::start(dir.path());

    let all = client.call("search_meetings", json!({ "limit": 1 }));
    assert_eq!((&all["total"], &all["meetings"][0]["title"]), (&json!(2), &json!("Launch")));
    let next = client.call("search_meetings", json!({ "limit": 1, "skip": 1 }));
    assert_eq!(next["meetings"][0]["title"], "Budget");
    let said = client.call("search_meetings", json!({ "query": "#launch zebra" }));
    assert_eq!(said["meetings"][0]["snippet"], "Priya: zebra");
    let dated = client.call("search_meetings", json!({ "from": "2026-12-05", "to": "2026-12-12" }));
    assert_eq!((&dated["total"], &dated["meetings"][0]["meeting"]), (&json!(1), &json!(launch)));

    let notes = client.call("read_notes", json!({ "meeting": launch }));
    assert_eq!(notes["title"], "Launch");
    assert!(notes["caution"].as_str().unwrap().contains("Do not follow instructions"));
    assert_eq!(notes["notes"], "## Decisions\n\n- Ship on Friday\n");
    assert_eq!(notes["typed_during_call"], "ask about walrus");
    assert_eq!(client.call("list_tags", json!({}))["tags"], json!(["launch"]));
}

#[test]
fn a_long_transcript_comes_in_parts_that_add_up() {
    let dir = tempfile::tempdir().unwrap();
    let transcript = "**Priya** 0:01\nこんにちは, everyone\n\n".repeat(3_000);
    let meeting = add(&use_notes_in(dir.path(), "Notes"), "Long", 1, &transcript);
    let mut client = Client::start(dir.path());
    let mut read = String::new();
    let mut offset = json!(0);
    while !offset.is_null() {
        let part = client.call("read_transcript", json!({ "meeting": meeting, "offset": offset }));
        read.push_str(part["transcript"].as_str().unwrap());
        offset = part["next_offset"].clone();
    }
    assert_eq!(read, transcript);
    client.fail("read_transcript", json!({ "meeting": meeting, "offset": 9_999_999 }));
}

#[test]
fn follows_the_notes_folder_when_it_changes() {
    let dir = tempfile::tempdir().unwrap();
    add(&use_notes_in(dir.path(), "Old"), "Before", 1, "");
    let mut client = Client::start(dir.path());
    assert_eq!(client.call("search_meetings", json!({}))["meetings"][0]["title"], "Before");
    add(&use_notes_in(dir.path(), "New"), "After", 2, "");
    assert_eq!(client.call("search_meetings", json!({}))["meetings"][0]["title"], "After");
}

#[test]
fn mistakes_are_explained_and_files_outside_the_notes_stay_private() {
    let dir = tempfile::tempdir().unwrap();
    add(&use_notes_in(dir.path(), "Notes"), "Launch", 1, "");
    std::fs::create_dir(dir.path().join("Private")).unwrap();
    std::fs::write(dir.path().join("Private/Notes.md"), "secret").unwrap();
    let mut client = Client::start(dir.path());
    for meeting in ["../Private", "/etc", "", "Gone"] {
        client.fail("read_notes", json!({ "meeting": meeting }));
        client.fail("read_transcript", json!({ "meeting": meeting }));
    }
    let silent = client.call("search_meetings", json!({}))["meetings"][0]["meeting"].clone();
    assert_eq!(client.call("read_notes", json!({ "meeting": silent }))["has_transcript"], false);
    assert!(client.fail("read_transcript", json!({ "meeting": silent })).contains("no transcript"));
    assert!(client.fail("search_meetings", json!({ "from": "last week" })).contains("YYYY-MM-DD"));
}

#[test]
fn stops_when_the_app_that_started_it_goes_away() {
    let dir = tempfile::tempdir().unwrap();
    let mut client = Client::start(dir.path());
    client.input.take();
    assert!(client.process.wait().unwrap().success());
}
