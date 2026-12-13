//! Quick select for zellij, after tmux-thumbs. The plugin opens as a
//! borderless floating pane over the focused pane and redraws that pane's
//! screen with a label on each token. Typing a label copies the token and
//! closes the plugin. Escape closes it without copying.
//!
//! zellij's regex highlights color text but can't draw a label, so the
//! plugin draws the screen itself, as plain text without the pane's colors.

use std::collections::BTreeMap;

use regex::Regex;
use zellij_tile::prelude::*;

// The token pattern of mux-hints: a URL, a UUID, a path with an optional
// :line:column, a git hash, an IP address, or a number of four or more
// digits. Alternatives match left to right, so the longer forms come first.
const TOKEN_PATTERN: &str = r#"(?:https?|ftp|file)://[^\s<>"`']+|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}|(?:~|\.{1,2})?(?:/[\w.@+-]+)+/?(?::\d+){0,2}|[\w.-]+(?:/[\w.@+-]+)+(?::\d+){0,2}|\b[0-9a-f]{7,40}\b|\b\d{1,3}(?:\.\d{1,3}){3}(?::\d+)?\b|\b\d{4,}\b"#;

// Punctuation that ends a sentence, trimmed from the end of a token.
const TRAILING: &[char] = &['.', ',', ';', ':', '!', '?', ')', ']'];

// Home row first, so the newest tokens get the keys under the fingers.
const ALPHABET: &str = "asdfghjklqwertyuiopzxcvbnm";

const DIM: &str = "\x1b[2m";
const TOKEN: &str = "\x1b[33m";
const LABEL: &str = "\x1b[1;30;43m";
const RESET: &str = "\x1b[0m";

/// A token occurrence on one screen line, in columns.
struct Span {
    row: usize,
    col: usize,
    len: usize,
    token: usize,
}

#[derive(Default)]
struct State {
    granted: bool,
    active_tab: Option<usize>,
    panes: Option<PaneManifest>,
    started: bool,
    lines: Vec<String>,
    tokens: Vec<String>,
    labels: Vec<String>,
    spans: Vec<Span>,
    typed: String,
}

register_plugin!(State);

impl ZellijPlugin for State {
    fn load(&mut self, _configuration: BTreeMap<String, String>) {
        request_permission(&[
            PermissionType::ReadApplicationState,
            PermissionType::ChangeApplicationState,
            PermissionType::ReadPaneContents,
            PermissionType::WriteToClipboard,
        ]);
        subscribe(&[
            EventType::PermissionRequestResult,
            EventType::TabUpdate,
            EventType::PaneUpdate,
            EventType::Key,
        ]);
    }

    fn update(&mut self, event: Event) -> bool {
        match event {
            Event::PermissionRequestResult(PermissionStatus::Granted) => self.granted = true,
            Event::PermissionRequestResult(PermissionStatus::Denied) => close_self(),
            Event::TabUpdate(tabs) => {
                self.active_tab = tabs.iter().find(|t| t.active).map(|t| t.position);
            }
            Event::PaneUpdate(panes) => self.panes = Some(panes),
            Event::Key(key) => return self.key(key),
            _ => return false,
        }
        self.start();
        true
    }

    fn render(&mut self, rows: usize, cols: usize) {
        for (row, line) in self.lines.iter().enumerate().take(rows) {
            let spans: Vec<&Span> = self.spans.iter().filter(|s| s.row == row).collect();
            print!("{}", self.render_line(line, &spans, cols));
            if row + 1 < rows {
                println!();
            }
        }
    }
}

impl State {
    /// Reads the focused pane and covers it, once the permissions and the
    /// first tab and pane updates have arrived.
    fn start(&mut self) {
        if self.started || !self.granted {
            return;
        }
        let (Some(tab), Some(panes)) = (self.active_tab, &self.panes) else {
            return;
        };
        let Some(target) = get_focused_pane(tab, panes) else {
            return;
        };
        self.started = true;

        let pane_id = PaneId::Terminal(target.id);
        let Ok(contents) = get_pane_scrollback(pane_id, false) else {
            close_self();
            return;
        };
        self.scan(contents.viewport);
        if self.tokens.is_empty() {
            close_self();
            return;
        }

        let coordinates = FloatingPaneCoordinates::new(
            Some(target.pane_content_x.to_string()),
            Some(target.pane_content_y.to_string()),
            Some(target.pane_content_columns.to_string()),
            Some(target.pane_content_rows.to_string()),
            None,
            Some(true),
        );
        if let Some(coordinates) = coordinates {
            let own = PaneId::Plugin(get_plugin_ids().plugin_id);
            change_floating_panes_coordinates(vec![(own, coordinates)]);
        }
    }

    /// Finds the tokens on the screen. A token seen more than once keeps
    /// one label, and the tokens nearest the bottom get the first labels.
    fn scan(&mut self, lines: Vec<String>) {
        let pattern = Regex::new(TOKEN_PATTERN).expect("TOKEN_PATTERN is valid");
        for (row, line) in lines.iter().enumerate() {
            for found in pattern.find_iter(line) {
                let text = found.as_str().trim_end_matches(TRAILING);
                if text.chars().count() < 2 {
                    continue;
                }
                let token = match self.tokens.iter().position(|t| t == text) {
                    Some(index) => index,
                    None => {
                        self.tokens.push(text.to_string());
                        self.tokens.len() - 1
                    }
                };
                self.spans.push(Span {
                    row,
                    col: line[..found.start()].chars().count(),
                    len: text.chars().count(),
                    token,
                });
            }
        }
        self.lines = lines;

        // Labels go out in order of last appearance, newest first.
        let mut order: Vec<usize> = Vec::new();
        for span in self.spans.iter().rev() {
            if !order.contains(&span.token) {
                order.push(span.token);
            }
        }
        let labels = make_labels(order.len());
        self.labels = vec![String::new(); self.tokens.len()];
        for (label, token) in labels.into_iter().zip(order) {
            self.labels[token] = label;
        }
    }

    fn key(&mut self, key: KeyWithModifier) -> bool {
        match key.bare_key {
            BareKey::Esc => close_self(),
            BareKey::Backspace => {
                self.typed.pop();
            }
            BareKey::Char(c) if key.key_modifiers.is_empty() => {
                self.typed.push(c);
                self.pick();
            }
            _ => return false,
        }
        true
    }

    /// Copies the token whose label the user typed in full. A prefix that
    /// no label starts with starts over.
    fn pick(&mut self) {
        if let Some(token) = self.labels.iter().position(|l| *l == self.typed) {
            copy_to_clipboard(self.tokens[token].clone());
            close_self();
            return;
        }
        if !self.labels.iter().any(|l| l.starts_with(&self.typed)) {
            self.typed.clear();
        }
    }

    /// Dims the line, colors the tokens whose label still matches what
    /// the user typed, and writes the label over the start of each.
    fn render_line(&self, line: &str, spans: &[&Span], cols: usize) -> String {
        let chars: Vec<char> = line.chars().take(cols).collect();
        let mut out = String::from(DIM);
        let mut col = 0;
        for span in spans {
            let label = &self.labels[span.token];
            if span.col < col || !label.starts_with(&self.typed) {
                continue;
            }
            let end = (span.col + span.len).min(chars.len());
            out.extend(&chars[col..span.col.min(chars.len())]);
            let rest = label.len().min(end.saturating_sub(span.col));
            out.push_str(RESET);
            out.push_str(LABEL);
            out.push_str(&label[..rest]);
            out.push_str(RESET);
            out.push_str(TOKEN);
            out.extend(&chars[(span.col + rest).min(end)..end]);
            out.push_str(RESET);
            out.push_str(DIM);
            col = end;
        }
        if col < chars.len() {
            out.extend(&chars[col..]);
        }
        out.push_str(RESET);
        out
    }
}

/// Returns `count` labels that are prefix free: single letters while the
/// alphabet lasts, then two letters each.
fn make_labels(count: usize) -> Vec<String> {
    let letters: Vec<char> = ALPHABET.chars().collect();
    if count <= letters.len() {
        return letters.iter().take(count).map(|c| c.to_string()).collect();
    }
    letters
        .iter()
        .flat_map(|a| letters.iter().map(move |b| format!("{a}{b}")))
        .take(count)
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn scanned(lines: &[&str]) -> State {
        let mut state = State::default();
        state.scan(lines.iter().map(|l| l.to_string()).collect());
        state
    }

    #[test]
    fn newest_token_gets_first_label() {
        let state = scanned(&["old src/main.rs", "new https://example.com/a."]);
        assert_eq!(state.tokens, ["src/main.rs", "https://example.com/a"]);
        assert_eq!(state.labels, ["s", "a"]);
    }

    #[test]
    fn repeated_token_keeps_one_label() {
        let state = scanned(&["abc1234 x", "y abc1234"]);
        assert_eq!(state.tokens, ["abc1234"]);
        assert_eq!(state.spans.len(), 2);
    }

    #[test]
    fn labels_stay_prefix_free() {
        let labels = make_labels(30);
        assert!(labels.iter().all(|l| l.len() == 2));
        assert_eq!(labels.len(), 30);
    }

    #[test]
    fn label_covers_token_start() {
        let state = scanned(&["at 12345 now"]);
        let spans: Vec<&Span> = state.spans.iter().collect();
        let line = state.render_line(&state.lines[0], &spans, 80);
        assert!(line.contains(&format!("{LABEL}a{RESET}{TOKEN}2345")));
    }
}
