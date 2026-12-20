# app/: the Windows state machine (sub-task 6)

A port of `Sources/AnnoteApp/App/AppModel.swift`. It touches nothing outside `annote-core`. Every system call is a trait in `services.rs`. `fakes.rs` has a fake for each and a `Rig`, the Rust version of `AnnoteChecks/Fakes.swift`.

## Rules for everyone

- One owner per file (list in `mod.rs` and `win/mod.rs`). Edit only your files. A change to a lead file (`types`, `services`, `api`, `model`, `fakes`, `mod`, `win/mod.rs`) is a request to the lead: say what and why in your final report. Adding a private helper or a field to your own state struct is fine. Do not rename or remove a field or method that another area reads.
- The model is single threaded and never waits. A finished selection, a timer and a key press come back as an `Event`.
- Port behaviour from the Swift, including its comments' rules (AGENTS.md "Interaction model"). Cite the Swift line in a comment only when the reason is not obvious.
- UI words come from `annote_core::words` and `annote_core::note_rules`. Never type a UI string or a number the core already has.
- Put tests at the bottom of your file in `#[cfg(test)] mod tests`, using `Rig`. Port the matching checks from `Sources/AnnoteChecks` (the file is named in your brief). Name each test after what it proves.
- Other areas are being written at the same time. A test of yours may reach another area's `todo!()`. Re-run after a short wait (`sleep 45`) up to five times. If it still panics, say so in your report and do not implement that function yourself. A compile error in a file you do not own: wait and retry, do not fix it.

## Commands (run from `windows/src-tauri`)

```
export PATH=$HOME/.cargo/bin:/tmp/shim:$PATH
cargo test --offline --lib app::<area>          # your tests
cargo clippy --offline --all-targets -- -D warnings
cargo check --offline --target x86_64-pc-windows-msvc --all-targets
```

`/tmp/shim` holds a stand-in `llvm-rc` so the Windows target type-checks on a Mac. It is not a real Windows build. Nothing here has run on Windows: say "type-checked" and never "works".

## Not allowed

No new crates. No network. No file reads of the user's content outside the vault. Never log a note, a picture or a quote. Never poll the clipboard. Never take focus unprompted.
