import { defineConfig } from "vite";

// Rutas relativas: la misma página sirve desde el servidor propio y desde una carpeta de Pages.
export default defineConfig({
  base: "./",
  build: { target: "es2022", assetsInlineLimit: 0 },
  server: { proxy: { "/api": "http://127.0.0.1:8000" } },
});
