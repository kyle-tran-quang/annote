import type { Command, UiState } from "../appTypes.ts";

export interface SurfaceProps {
  state: UiState;
  send: (cmd: Command) => void;
}
