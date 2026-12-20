import type { LibCommand, LibState } from "./libTypes.ts";

/** What every Library component gets. The page holds no rules: it draws `state` and calls `send`. */
export interface LibProps {
  state: LibState;
  send: (cmd: LibCommand) => void;
}
