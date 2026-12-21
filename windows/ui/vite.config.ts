import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

// https://vitejs.dev/config/
export default defineConfig({
  plugins: [react()],
  // Relative asset URLs so the Tauri webview can load dist/ from its own origin or from disk.
  base: "./",
  // Tauri dev server listens on 5173 by default.
  server: {
    port: 5173,
    strictPort: true,
  },
  build: {
    // Tauri uses Chromium on Windows — target modern JS.
    target: "chrome105",
    outDir: "dist",
    sourcemap: false,
  },
});
