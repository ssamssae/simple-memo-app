import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
import aitDevtools from "@apps-in-toss/devtools/unplugin";

// devtools(모의 SDK·패널)는 개발 서버에서만 켠다. 빌드는 실제 SDK 만 쓴다.
export default defineConfig(({ command }) => ({
  plugins: [...(command === "serve" ? [aitDevtools.vite()] : []), react()],
  server: { port: 3000, strictPort: true },
  build: { target: "es2022" },
}));
