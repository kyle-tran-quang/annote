# Usage strings for Info.plist

The real app needs both of these in its Info.plist. A SwiftPM executable has no Info.plist, so `scripts/bundle.sh` reads the two lines below and writes them into `build/Annote.app/Contents/Info.plist`. Edit them here, not in the script.

Without them, macOS ends the process the first time the app asks for the microphone or speech recognition (documented behavior, not reproduced here). `Dictation.start()` checks for both keys first and goes to `.unavailable` instead.

The lines are read by `bundle.sh` with `sed`. Keep the format `Key: text`, one line each, no vendor names.

NSMicrophoneUsageDescription: Annote listens only while you dictate a note.
NSSpeechRecognitionUsageDescription: Annote turns your voice into text on this Mac. Nothing leaves it.
