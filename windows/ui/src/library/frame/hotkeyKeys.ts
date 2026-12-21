// The save shortcut is stored with the Mac's modifier bits and key codes, on both platforms (core/src/hotkey.rs).
// The Windows shell turns them into Windows keys when it registers the shortcut. So the recorder sends these.
// Only keys the shell can register are here. Any other key is ignored while recording.

export const MOD_CMD = 0x100; // the Windows key
export const MOD_SHIFT = 0x200;
export const MOD_OPTION = 0x800; // Alt
export const MOD_CONTROL = 0x1000; // Ctrl

type Key = [keyCode: number, name: string];

const KEYS: Record<string, Key> = {
  Space: [49, "Space"],
  Enter: [36, "Return"],
  Tab: [48, "Tab"],
  Backspace: [51, "Delete"],
  Delete: [117, "Forward Delete"],
  ArrowLeft: [123, "Left"],
  ArrowRight: [124, "Right"],
  ArrowDown: [125, "Down"],
  ArrowUp: [126, "Up"],
  Home: [115, "Home"],
  End: [119, "End"],
  PageUp: [116, "Page Up"],
  PageDown: [121, "Page Down"],
  F1: [122, "F1"], F2: [120, "F2"], F3: [99, "F3"], F4: [118, "F4"], F5: [96, "F5"], F6: [97, "F6"],
  F7: [98, "F7"], F8: [100, "F8"], F9: [101, "F9"], F10: [109, "F10"], F11: [103, "F11"], F12: [111, "F12"],
  KeyA: [0, "A"], KeyS: [1, "S"], KeyD: [2, "D"], KeyF: [3, "F"], KeyH: [4, "H"], KeyG: [5, "G"],
  KeyZ: [6, "Z"], KeyX: [7, "X"], KeyC: [8, "C"], KeyV: [9, "V"], KeyB: [11, "B"], KeyQ: [12, "Q"],
  KeyW: [13, "W"], KeyE: [14, "E"], KeyR: [15, "R"], KeyY: [16, "Y"], KeyT: [17, "T"], KeyO: [31, "O"],
  KeyU: [32, "U"], KeyI: [34, "I"], KeyP: [35, "P"], KeyL: [37, "L"], KeyJ: [38, "J"], KeyK: [40, "K"],
  KeyN: [45, "N"], KeyM: [46, "M"],
  Digit1: [18, "1"], Digit2: [19, "2"], Digit3: [20, "3"], Digit4: [21, "4"], Digit5: [23, "5"],
  Digit6: [22, "6"], Digit7: [26, "7"], Digit8: [28, "8"], Digit9: [25, "9"], Digit0: [29, "0"],
};

/** The shortcut for a key press, or null when the key is a modifier on its own or one the shell cannot register. */
export function hotkeyFromEvent(e: {
  code: string;
  ctrlKey: boolean;
  shiftKey: boolean;
  altKey: boolean;
  metaKey: boolean;
}): { keyCode: number; modifiers: number; key: string } | null {
  const k = KEYS[e.code];
  if (!k) return null;
  const modifiers =
    (e.ctrlKey ? MOD_CONTROL : 0) | (e.altKey ? MOD_OPTION : 0) | (e.shiftKey ? MOD_SHIFT : 0) | (e.metaKey ? MOD_CMD : 0);
  return { keyCode: k[0], modifiers, key: k[1] };
}
