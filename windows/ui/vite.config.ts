import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

// https://vitejs.dev/config/
export default defineConfig({
  plugins: [react()],
  // Tauri dev server listens on 5173 by default.
  server: {
    port: 5173,
    strictPort: true,
  },
  build: {
    // Tauri uses Chromium on Windows — target modern JS.
    target: "chrome105",
    outDir: "dist",
  },
});
