//! A small JSON reader and writer that gives the same bytes as Foundation's `JSONSerialization`.
//!
//! The core cannot use `serde_json` (dev-dependency only), and item files must stay byte-compatible with the
//! Swift app, so the three output shapes the app uses are written here:
//! - `string` and `compact`: `.withoutEscapingSlashes`, as `ItemFile` and `vault.json` use.
//! - `pretty`: `.prettyPrinted, .sortedKeys`, as `project.json` uses. It escapes `/` as `\/` and writes `{\n\n}` for an empty object.

use std::collections::BTreeMap;

#[derive(Debug, Clone, PartialEq)]
pub enum Value {
    Null,
    Bool(bool),
    Int(i64),
    Float(f64),
    Str(String),
    Array(Vec<Value>),
    Object(BTreeMap<String, Value>),
}

impl Value {
    pub fn as_str(&self) -> Option<&str> {
        match self {
            Value::Str(s) => Some(s),
            _ => None,
        }
    }

    /// Swift `as? Int` on a parsed value: a whole number, a float with no fraction, and `true` or `false` as 1 and 0.
    pub fn as_int(&self) -> Option<i64> {
        match self {
            Value::Int(n) => Some(*n),
            Value::Float(f) if f.fract() == 0.0 && f.abs() < 9.2e18 => Some(*f as i64),
            Value::Bool(b) => Some(*b as i64),
            _ => None,
        }
    }

    /// Swift `as? Bool` on a parsed value: `true`, `false`, and the numbers 1 and 0.
    pub fn as_bool(&self) -> Option<bool> {
        match self {
            Value::Bool(b) => Some(*b),
            Value::Int(0) => Some(false),
            Value::Int(1) => Some(true),
            _ => None,
        }
    }

    pub fn as_object(&self) -> Option<&BTreeMap<String, Value>> {
        match self {
            Value::Object(o) => Some(o),
            _ => None,
        }
    }

    /// Swift `as? [String: String]`: every value must be text.
    pub fn as_string_map(&self) -> Option<BTreeMap<String, String>> {
        self.as_object()?
            .iter()
            .map(|(k, v)| v.as_str().map(|s| (k.clone(), s.to_string())))
            .collect()
    }
}

// MARK: writing

/// One JSON string with quotes. Control characters are `\u00xx` in lower case, `\b \f \n \r \t` use their short form.
/// `/` is not escaped, and nothing above U+001F is.
pub fn string(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 2);
    out.push('"');
    escape_into(&mut out, s, false);
    out.push('"');
    out
}

fn escape_into(out: &mut String, s: &str, slash: bool) {
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '/' if slash => out.push_str("\\/"),
            '\u{8}' => out.push_str("\\b"),
            '\u{c}' => out.push_str("\\f"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
}

fn number(f: f64) -> String {
    if f.fract() == 0.0 && f.abs() < 1e15 {
        format!("{}", f as i64)
    } else {
        format!("{f}")
    }
}

/// No spaces, keys sorted, no slash escaping. `vault.json` is written this way.
pub fn compact(v: &Value) -> String {
    match v {
        Value::Null => "null".into(),
        Value::Bool(b) => b.to_string(),
        Value::Int(n) => n.to_string(),
        Value::Float(f) => number(*f),
        Value::Str(s) => string(s),
        Value::Array(a) => format!("[{}]", a.iter().map(compact).collect::<Vec<_>>().join(",")),
        Value::Object(o) => format!(
            "{{{}}}",
            o.iter().map(|(k, v)| format!("{}:{}", string(k), compact(v))).collect::<Vec<_>>().join(",")
        ),
    }
}

/// `.prettyPrinted, .sortedKeys`: two spaces, `"key" : value`, slashes escaped. `project.json` is written this way.
pub fn pretty(v: &Value) -> String {
    let mut out = String::new();
    pretty_into(&mut out, v, 0);
    out
}

fn pretty_into(out: &mut String, v: &Value, depth: usize) {
    let pad = "  ".repeat(depth);
    match v {
        Value::Str(s) => {
            out.push('"');
            escape_into(out, s, true);
            out.push('"');
        }
        Value::Array(a) if a.is_empty() => out.push_str(&format!("[\n\n{pad}]")),
        Value::Object(o) if o.is_empty() => out.push_str(&format!("{{\n\n{pad}}}")),
        Value::Array(a) => {
            out.push_str("[\n");
            for (i, x) in a.iter().enumerate() {
                out.push_str(&pad);
                out.push_str("  ");
                pretty_into(out, x, depth + 1);
                out.push_str(if i + 1 < a.len() { ",\n" } else { "\n" });
            }
            out.push_str(&pad);
            out.push(']');
        }
        Value::Object(o) => {
            out.push_str("{\n");
            for (i, (k, x)) in o.iter().enumerate() {
                out.push_str(&pad);
                out.push_str("  \"");
                escape_into(out, k, true);
                out.push_str("\" : ");
                pretty_into(out, x, depth + 1);
                out.push_str(if i + 1 < o.len() { ",\n" } else { "\n" });
            }
            out.push_str(&pad);
            out.push('}');
        }
        other => out.push_str(&compact(other)),
    }
}

// MARK: reading

/// `JSONSerialization.jsonObject(with:options: .fragmentsAllowed)`. nil when it would throw.
/// A single trailing comma (`[1,]`, `{"a":1,}`) is read, as Foundation does.
pub fn parse(text: &str) -> Option<Value> {
    let mut p = Parser { b: text.as_bytes(), i: 0 };
    p.ws();
    let v = p.value(0)?;
    p.ws();
    (p.i == p.b.len()).then_some(v)
}

struct Parser<'a> {
    b: &'a [u8],
    i: usize,
}

impl Parser<'_> {
    fn ws(&mut self) {
        while matches!(self.b.get(self.i), Some(b' ' | b'\t' | b'\n' | b'\r')) {
            self.i += 1;
        }
    }

    fn eat(&mut self, lit: &str) -> bool {
        if self.b[self.i..].starts_with(lit.as_bytes()) {
            self.i += lit.len();
            true
        } else {
            false
        }
    }

    fn value(&mut self, depth: usize) -> Option<Value> {
        if depth > 512 {
            return None;
        }
        match *self.b.get(self.i)? {
            b'{' => self.object(depth),
            b'[' => self.array(depth),
            b'"' => self.str().map(Value::Str),
            b't' => self.eat("true").then_some(Value::Bool(true)),
            b'f' => self.eat("false").then_some(Value::Bool(false)),
            b'n' => self.eat("null").then_some(Value::Null),
            b'-' | b'0'..=b'9' => self.num(),
            _ => None,
        }
    }

    fn object(&mut self, depth: usize) -> Option<Value> {
        self.i += 1;
        let mut m = BTreeMap::new();
        self.ws();
        if self.eat("}") {
            return Some(Value::Object(m));
        }
        loop {
            self.ws();
            if self.eat("}") && !m.is_empty() {
                return Some(Value::Object(m));
            }
            if self.b.get(self.i) != Some(&b'"') {
                return None;
            }
            let k = self.str()?;
            self.ws();
            if !self.eat(":") {
                return None;
            }
            self.ws();
            let v = self.value(depth + 1)?;
            m.insert(k, v);
            self.ws();
            if self.eat(",") {
                continue;
            }
            return self.eat("}").then_some(Value::Object(m));
        }
    }

    fn array(&mut self, depth: usize) -> Option<Value> {
        self.i += 1;
        let mut a = Vec::new();
        self.ws();
        if self.eat("]") {
            return Some(Value::Array(a));
        }
        loop {
            self.ws();
            if !a.is_empty() && self.eat("]") {
                return Some(Value::Array(a));
            }
            a.push(self.value(depth + 1)?);
            self.ws();
            if self.eat(",") {
                continue;
            }
            return self.eat("]").then_some(Value::Array(a));
        }
    }

    fn hex4(&mut self) -> Option<u32> {
        let h = self.b.get(self.i..self.i + 4)?;
        let n = u32::from_str_radix(std::str::from_utf8(h).ok()?, 16).ok()?;
        if !h.iter().all(u8::is_ascii_hexdigit) {
            return None;
        }
        self.i += 4;
        Some(n)
    }

    fn str(&mut self) -> Option<String> {
        self.i += 1;
        let mut out: Vec<u8> = Vec::new();
        loop {
            let c = *self.b.get(self.i)?;
            self.i += 1;
            match c {
                b'"' => return String::from_utf8(out).ok(),
                b'\\' => {
                    let e = *self.b.get(self.i)?;
                    self.i += 1;
                    let ch = match e {
                        b'"' => '"',
                        b'\\' => '\\',
                        b'/' => '/',
                        b'b' => '\u{8}',
                        b'f' => '\u{c}',
                        b'n' => '\n',
                        b'r' => '\r',
                        b't' => '\t',
                        b'u' => {
                            let hi = self.hex4()?;
                            if (0xD800..0xDC00).contains(&hi) {
                                if !self.eat("\\u") {
                                    return None;
                                }
                                let lo = self.hex4()?;
                                if !(0xDC00..0xE000).contains(&lo) {
                                    return None;
                                }
                                char::from_u32(0x10000 + ((hi - 0xD800) << 10) + (lo - 0xDC00))?
                            } else {
                                char::from_u32(hi)?
                            }
                        }
                        _ => return None,
                    };
                    let mut buf = [0u8; 4];
                    out.extend_from_slice(ch.encode_utf8(&mut buf).as_bytes());
                }
                0..=0x1f => return None,
                _ => out.push(c),
            }
        }
    }

    fn num(&mut self) -> Option<Value> {
        let start = self.i;
        if self.b[self.i] == b'-' {
            self.i += 1;
        }
        let digits = |p: &mut Self| {
            let s = p.i;
            while p.b.get(p.i).is_some_and(u8::is_ascii_digit) {
                p.i += 1;
            }
            p.i - s
        };
        let first = self.b.get(self.i).copied();
        let n = digits(self);
        if n == 0 || (first == Some(b'0') && n > 1) {
            return None;
        }
        let mut float = false;
        if self.b.get(self.i) == Some(&b'.') {
            self.i += 1;
            float = true;
            if digits(self) == 0 {
                return None;
            }
        }
        if matches!(self.b.get(self.i), Some(b'e' | b'E')) {
            self.i += 1;
            float = true;
            if matches!(self.b.get(self.i), Some(b'+' | b'-')) {
                self.i += 1;
            }
            if digits(self) == 0 {
                return None;
            }
        }
        let t = std::str::from_utf8(&self.b[start..self.i]).ok()?;
        if !float {
            if let Ok(n) = t.parse::<i64>() {
                return Some(Value::Int(n));
            }
        }
        t.parse::<f64>().ok().map(Value::Float)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn strings_escape_like_foundation() {
        assert_eq!(string("a\u{1}\u{8}\u{c}\u{1f}\u{7f}\u{2028}\r/\"\\"), "\"a\\u0001\\b\\f\\u001f\u{7f}\u{2028}\\r/\\\"\\\\\"");
    }

    #[test]
    fn reads_what_foundation_reads() {
        assert_eq!(parse("\"\\ud83d\\ude00\""), Some(Value::Str("\u{1F600}".into())));
        assert_eq!(parse(" 5 ").and_then(|v| v.as_int()), Some(5));
        assert_eq!(parse("1e2").and_then(|v| v.as_int()), Some(100));
        assert_eq!(parse("134.5").and_then(|v| v.as_int()), None);
        assert_eq!(parse("true").and_then(|v| v.as_int()), Some(1));
        assert_eq!(parse("-0").and_then(|v| v.as_int()), Some(0));
        assert_eq!(parse("[1,]"), Some(Value::Array(vec![Value::Int(1)])));
        assert!(parse("{\"a\":1,}").is_some());
    }

    #[test]
    fn refuses_what_foundation_refuses() {
        for bad in ["\"\\ud83d\"", "01", "\"a\tb\"", "5 x", "", "{", "[1", "{\"a\"}", "[1,,2]", "[,1]", "{,}"] {
            assert!(parse(bad).is_none(), "{bad:?}");
        }
    }

    #[test]
    fn pretty_matches_foundation_layout() {
        let mut o = BTreeMap::new();
        o.insert("name".to_string(), Value::Str("a/b".into()));
        o.insert("e".to_string(), Value::Object(BTreeMap::new()));
        o.insert("version".to_string(), Value::Int(1));
        assert_eq!(pretty(&Value::Object(o)), "{\n  \"e\" : {\n\n  },\n  \"name\" : \"a\\/b\",\n  \"version\" : 1\n}");
    }
}
