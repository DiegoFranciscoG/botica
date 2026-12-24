import { defineConfig, devices } from "@playwright/test";

const server = process.env.BOTICA_URL;

export default defineConfig({
  testDir: "e2e",
  timeout: 30_000,
  forbidOnly: Boolean(process.env.CI),
  reporter: process.env.CI ? [["list"], ["html", { open: "never" }]] : "list",
  use: {
    baseURL: server ?? "http://localhost:4173/",
    locale: "es-EC",
    timezoneId: "America/Guayaquil",
    // Para usar un Chromium ya instalado en lugar del que descarga Playwright.
    launchOptions: { executablePath: process.env.CHROMIUM || undefined },
  },
  projects: [
    { name: "escritorio", use: { ...devices["Desktop Chrome"], viewport: { width: 1440, height: 900 } } },
    { name: "telefono", use: { ...devices["Pixel 7"] } },
  ],
  webServer: server
    ? undefined
    : {
        command: "npx vite preview --port 4173 --strictPort",
        url: "http://localhost:4173/",
        reuseExistingServer: !process.env.CI,
      },
});
