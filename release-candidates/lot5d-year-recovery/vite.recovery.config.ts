// Dedicated command only: no effect on standard dev, build or Vercel.
import { defineConfig, loadEnv } from "vite";
import react from "@vitejs/plugin-react";
import { fileURLToPath } from "node:url";

export default defineConfig(({ command, mode }) => {
  const env = loadEnv(mode, process.cwd(), "VITE_");
  if (command !== "serve" || mode !== "lot5d-recovery" ||
      env.VITE_SUPABASE_URL !== "http://127.0.0.1:54321" ||
      env.VITE_SCHOOLNET_LOT5D_RECOVERY_TEST !== "isolated-ci") {
    throw new Error("Configuration réservée à la recette locale 5.D.");
  }
  return {
    plugins: [react()],
    resolve: { alias: { "@": fileURLToPath(new URL("../../src", import.meta.url)) } },
    server: {
      host: "127.0.0.1", port: 5173, strictPort: true,
      proxy: {
        "/api/lot5d/recovery": { target: "http://127.0.0.1:8787", changeOrigin: false },
      },
    },
  };
});
