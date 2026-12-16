//! Image build timestamp value type (`YYYYMMDD-HHMMSS`).

use std::fmt;

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash, Deserialize, Serialize)]
#[serde(transparent)]
pub struct BuildDate(String);

impl BuildDate {
    pub fn new(raw: impl Into<String>) -> Self {
        Self(raw.into())
    }

    pub fn as_str(&self) -> &str {
        &self.0
    }

    pub fn matches_day(&self, day: &str) -> bool {
        let mut self_digits = self.0.bytes().filter(u8::is_ascii_digit);
        for d in day.bytes().filter(u8::is_ascii_digit) {
            if self_digits.next() != Some(d) {
                return false;
            }
        }
        true
    }

    /// Render as `2025-06-25 03:01:17` when holding a 14-digit timestamp.
    pub fn formatted(&self) -> String {
        let mut buf = [0u8; 14];
        let mut len = 0usize;
        for byte in self.0.bytes().filter(u8::is_ascii_digit) {
            if len == buf.len() {
                return self.0.clone();
            }
            buf[len] = byte;
            len += 1;
        }

        if len != buf.len() {
            return self.0.clone();
        }

        let digits = std::str::from_utf8(&buf).expect("ASCII digits are valid UTF-8");
        format!(
            "{}-{}-{} {}:{}:{}",
            &digits[0..4],
            &digits[4..6],
            &digits[6..8],
            &digits[8..10],
            &digits[10..12],
            &digits[12..14]
        )
    }
}

impl From<String> for BuildDate {
    fn from(value: String) -> Self {
        Self(value)
    }
}

impl From<&str> for BuildDate {
    fn from(value: &str) -> Self {
        Self(value.to_owned())
    }
}

impl AsRef<str> for BuildDate {
    fn as_ref(&self) -> &str {
        &self.0
    }
}

impl fmt::Display for BuildDate {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.0)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn matches_day_ignoring_separators_and_time() {
        let date = BuildDate::new("20250625-030117");
        assert!(date.matches_day(""));
        assert!(date.matches_day("20250625"));
        assert!(date.matches_day("2025-06-25"));
        assert!(!date.matches_day("20250626"));
    }

    #[test]
    fn formats_full_timestamps_and_preserves_other_values() {
        assert_eq!(
            BuildDate::new("20250625-030117").formatted(),
            "2025-06-25 03:01:17"
        );
        assert_eq!(BuildDate::new("2025-06-25").formatted(), "2025-06-25");
        assert_eq!(BuildDate::new("unknown").formatted(), "unknown");
    }
}
